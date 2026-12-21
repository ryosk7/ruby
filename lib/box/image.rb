# frozen_string_literal: true

require "prism"

# Ruby::Box::Image dumps what a box holds into one String and loads it into another box: the local variables and
# the receiver of a top-level binding, every class, module, method and constant the box's own code defined, and
# every value reachable from them, procs included.
#
#   bytes, losses = Ruby::Box::Image.dump(TOPLEVEL_BINDING)
#   failed = Ruby::Box::Image.load(bytes, TOPLEVEL_BINDING)   # in a fresh box
#
# Code is kept as source: Ruby keeps the source lines of a restricted box's code, and the node id of a method's or
# a proc's instructions finds its node in a parse of them. Loading evaluates a def again in the method's lexical
# nesting, and a proc again in environments rebuilt with the same locals, shared by the procs that shared them.
# What cannot be kept (an IO, a thread, a proc a C method made, a class defined in C) is named in losses with the
# reason, and the value that holds it is left out. Both run inside the box: the image holds only what the box's
# code could reach, and the host only moves the String.
class Ruby::Box
  module Image
    VERSION = 1
    STACK = [] # what nested evaluations read while a lexical nesting is rebuilt
    LEAF = [Rational, Complex, Regexp, Time, Encoding, Exception].freeze
    # Taken when this library loads, so that the box's code redefining them later does not change the image.
    DUMP = Marshal.method(:dump)
    LOAD = Marshal.method(:load)

class Unimageable < StandardError; end
# A value the image holds whose class is gone or is no longer of the kind it was (a class redefined since).
class Stale < StandardError; end

    # The modules reachable through constants from root.
    def self.modules_from(root)
      seen = {}.compare_by_identity
      queue = [root]
      while (m = queue.shift)
        next if seen[m]

        seen[m] = true
        m.constants(false).each do |c|
          next if m.autoload?(c)

          v = const_value(m, c)
          queue << v if v.is_a?(Module) && !v.singleton_class?
        rescue NameError, LoadError
          nil
        end
      end
      seen
    end

    # A constant's value: as the baseline has it when no code of the box's set it since, which reads no constant
    # again (a deprecated one would warn).
    def self.const_value(m, name)
      was = @baseline&.constants&.[](m)
      return was[name] if was&.key?(name) && const_place(m, name).nil?

      m.const_get(name, false)
    end

    # What the box holds before its own code runs: modules reachable through constants and their ancestors, with
    # the methods and constants each one has. None of it is dumped; a method or constant that differs from it
    # later is. Taken when this library is loaded; take it again after code that is not the box's own (a driver,
    # files that are loaded again before every load) has run.
    Baseline = Struct.new(:modules, :methods, :constants)

    def self.mark
      mods = {}.compare_by_identity
      modules_from(Object).each_key do |m|
        [m, m.singleton_class].each { |x| x.ancestors.each { mods[_1] = true } }
      end
      methods = {}.compare_by_identity
      constants = {}.compare_by_identity
      mods.each_key do |m|
        names = m.instance_methods(false) + m.private_instance_methods(false)
        methods[m] = names.to_h { [_1, m.instance_method(_1)] }
        constants[m] = m.constants(false).reject { m.autoload?(_1) }.to_h do |c|
          [c, const_value(m, c)]
        rescue NameError, LoadError
          [c, nil]
        end
      end
      @baseline = Baseline.new(mods, methods, constants).freeze
      nil
    end

    def self.baseline = @baseline

    mark

    # limit: about how many bytes the image may take; a root that would pass it is left out, and named in losses.
    def self.dump(binding, limit: nil) = Dumper.new(binding, limit).dump
    def self.load(bytes, binding) = Loader.new(bytes, binding).load

    # The box's own code: an eval, or a file below the working directory (a restricted box's project); not Ruby's
    # builtins (<internal:...>), a library's files, nor an eval a library's file ran.
    def self.user_path?(path)
      return false unless path.is_a?(String)
      return user_path?(path[/\A\(eval at (.*):\d+\)\z/, 1]) if path.start_with?("(eval at ")

      !path.start_with?("<") && (!path.start_with?("/") || path.start_with?("#{Dir.pwd}/"))
    end

    # Where a constant was set, if the box's code set it.
    def self.const_place(m, name)
      loc = m.const_source_location(name)
      loc && !loc.empty? && loc[1].positive? && user_path?(loc[0]) ? loc : nil # line 0: set by C or the prelude
    end

    # The node that compiled iseq, from a parse of the source lines Ruby kept for it.
    def self.node_of(iseq)
      lines = iseq&.script_lines or raise Unimageable, "its source was not kept"
      @parses ||= {}.compare_by_identity
      index = @parses[lines] ||= begin
        nodes = {}
        queue = [Prism.parse(lines.join).value]
        while (node = queue.shift)
          nodes[node.node_id] = node
          queue.concat(node.compact_child_nodes)
        end
        nodes
      end
      index[node_id(iseq)] or raise Unimageable, "its source was not found"
    end

    # Source that makes the proc again where its body ran.
    def self.proc_source(pr)
      node = node_of(RubyVM::InstructionSequence.of(pr))
      case node
      when Prism::LambdaNode then node.slice
      when Prism::BlockNode
        return "::Proc.new #{node.slice}" unless pr.lambda?

        params = node.parameters
        inner = params.is_a?(Prism::BlockParametersNode) ? params.slice.delete_prefix("|").delete_suffix("|") : nil
        "->#{inner ? "(#{inner})" : ''} #{params ? node.slice.sub(params.slice, '') : node.slice}"
      else raise Unimageable, "a proc from a #{node.class.name.split('::').last}"
      end
    end

    # The def of a method without its receiver: it is evaluated inside the method's owner.
    def self.def_source(um)
      node = node_of(RubyVM::InstructionSequence.of(um))
      raise Unimageable, "not made by a def" unless node.is_a?(Prism::DefNode)
      return node.slice unless node.receiver

      "def #{node.slice[(node.name_loc.start_offset - node.location.start_offset)..]}"
    end

    class Dumper
      def initialize(binding, limit)
        @limit = limit
        @weight = 0
        @top = binding
        @main = binding.receiver
        @top_keys = Image.env_levels(binding).map(&:first)
        @nodes = []
        @ids = {}.compare_by_identity
        @log = []
        @envs = {}
        @losses = []
        @mods = {}.compare_by_identity # user module => index
        @done = {}.compare_by_identity
      end

      def dump
        image = { "version" => VERSION, "features" => features }
        locals = {}
        Image.env_levels(@top).reverse_each { |_, names, values| names.zip(values) { |n, v| locals[n] = v } }
        image["locals"] = roots(locals)
        image["ivars"] = roots(@main.instance_variables.to_h { [_1, @main.instance_variable_get(_1)] })
        image["code"] = code
        image["modules"] = @mods.keys.map { module_entry(_1) }
        image["nodes"] = @nodes
        image["envs"] = @envs.values
        [DUMP.(image), @losses]
      end

      private

      # Each root on its own: one that holds something unimageable is left out and named.
      def roots(hash, prefix = "")
        hash.each_with_object({}) do |(name, value), out|
          guard("#{prefix}#{name}") { out[name] = enc(value) }
        end
      end

      # Runs the block; if what it encodes cannot be kept, undoes what it added and names it in losses.
      def guard(what)
        mark = [@nodes.size, @log.size, @envs.size, @mods.size, @weight]
        yield
      rescue Unimageable, TypeError => e
        rollback(mark)
        @weight = mark[4]
        @losses << [what, e.message]
        nil
      end

      def rollback((nodes, log, envs, mods))
        @log.pop(@log.size - log).each { @ids.delete(_1) }
        @nodes.pop(@nodes.size - nodes)
        @envs.keys.drop(envs).each { @envs.delete(_1) }
        @mods.keys.drop(mods).each { @mods.delete(_1) }
      end

      def features
        $LOADED_FEATURES.filter_map do |f|
          next if Image.user_path?(f) || !f.end_with?(".rb", ".so")

          dir = $LOAD_PATH.find { f.start_with?("#{_1}/") } or next
          f.delete_prefix("#{dir}/").sub(/\.(rb|so)\z/, "")
        end.uniq
      end

      # --- values ------------------------------------------------------------------------------------------------

      # A value in the image: an immediate as itself, a plain String as [nil, string, frozen] (the one Marshal
      # of the image keeps which strings are the same object), anything else as [node id].
      def enc(v)
        case v
        when nil, true, false, Integer, Float, Symbol then v
        when String
          return [ref(v)] unless v.class.equal?(String) && v.instance_variables.empty? && v.singleton_methods.empty?

          @weight += v.bytesize
          raise Unimageable, "the image passed its size limit" if @limit && @weight > @limit

          v.frozen? ? [nil, v, true] : [nil, v]
        else [ref(v)]
        end
      end

      def ref(v)
        return @ids[v] if @ids.key?(v)
        return add(v, [:main]) if v.equal?(@main)
        return add(v, [:mod, mod_ref(v)]) if v.is_a?(Module)

        id = add(v, nil)
        @nodes[id] = node(v)
        id
      end

      def add(v, node)
        @weight += 16 + (v.is_a?(String) ? v.bytesize : 0)
        raise Unimageable, "the image passed its size limit" if @limit && @weight > @limit

        @ids[v] = @nodes.size
        @nodes << node
        @log << v
        @ids[v]
      end

      def subclass(v, base) = v.class.equal?(base) ? nil : mod_ref(v.class)

      def node(v)
        raise Unimageable, "#{v.class} with singleton methods" if v.singleton_methods.any?

        case v
        when String
          raise Unimageable, "a String with instance variables" if v.instance_variables.any?

          [:str, String.new(v), v.frozen?, subclass(v, String)]
        when Array then [:ary, v.map { enc(_1) }, v.frozen?, subclass(v, Array)]
        when Hash
          dp = v.default_proc
          pairs = []
          v.each_pair { |k, x| pairs << enc(k) << enc(x) }
          [:hash, pairs, dp ? nil : enc(v.default), dp && enc(dp),
           v.compare_by_identity?, v.frozen?, subclass(v, Hash)]
        when Set then [:set, v.map { enc(_1) }, v.frozen?]
        when Range then [:range, enc(v.begin), enc(v.end), v.exclude_end?]
        when Proc then proc_node(v)
        when Struct then [:struct, mod_ref(v.class), v.to_a.map { enc(_1) }, v.frozen?, ivars(v)]
        when Data then [:data, mod_ref(v.class), v.to_h.transform_values { enc(_1) }]
        when *LEAF then [:leaf, DUMP.(v)]
        else
          raise Unimageable, "#{v.class} cannot be kept" unless user_module?(v.class) || plain_object?(v)

          [:obj, mod_ref(v.class), ivars(v), v.frozen?]
        end
      end

      def ivars(v) = v.instance_variables.to_h { [_1, enc(v.instance_variable_get(_1))] }

      # An object of a library class whose state is its instance variables, as Marshal would keep it.
      def plain_object?(v)
        !v.respond_to?(:marshal_dump, true) && !v.respond_to?(:_dump, true) && DUMP.(v.class.allocate) && true
      rescue StandardError
        false
      end

      def proc_node(pr)
        if pr.lambda? && RubyVM::InstructionSequence.of(pr).nil? && (sym = pr.inspect[/\(&:([^)]+)\)/, 1])
          return [:symproc, sym.to_sym]
        end

        binding = begin
          pr.binding
        rescue ArgumentError
          raise Unimageable, "a proc a C method made"
        end
        iseq = RubyVM::InstructionSequence.of(pr) or raise Unimageable, "a proc a C method made"
        source = Image.proc_source(pr)
        levels = Image.env_levels(binding)
        own = levels.take_while { |key, _, _| !@top_keys.include?(key) }
        anchored = own.size < levels.size
        own = own.reject { |_, names, _| names.empty? } # a level with no locals holds nothing
        [:proc, source, iseq.path, iseq.first_lineno, own.map { env_id(*_1) }, anchored,
         enc(binding.receiver), (Image.proc_nesting(pr) || []).map { mod_ref(_1) }]
      end

      def env_id(key, names, values)
        return @envs[key][0] if @envs.key?(key)

        @envs[key] = [@envs.size, names, nil]
        @envs[key][2] = values.map { enc(_1) }
        @envs[key][0]
      end

      # --- classes, modules and methods ----------------------------------------------------------------------------

      # A module the box's code made: one with no name, or named by a constant its code set. A box is not one: a
      # box that loaded a file is that file's top level, and main is extended with it, as Object is the top level.
      def user_module?(m)
        return true if @mods.key?(m)
        return false if m.singleton_class? || m.instance_of?(::Ruby::Box) || Image.baseline.modules.key?(m)
        return own_methods?(m) if m.name.nil?

        parent, _, base = m.name.rpartition("::")
        !Image.const_place(parent.empty? ? Object : Object.const_get(parent), base).nil?
      rescue NameError
        false
      end

      # An anonymous module is the box's own if its methods are (one with none, too).
      def own_methods?(m)
        (m.instance_methods(false) + m.private_instance_methods(false)).all? do |name|
          Image.user_path?(m.instance_method(name).source_location&.first)
        end
      end

      def mod_ref(m)
        if m.singleton_class?
          return [:main_singleton] if m.equal?(@main.singleton_class)
          return [:singleton_of, mod_ref(m.attached_object)] if m.attached_object.is_a?(Module)

          raise Unimageable, "the singleton class of a #{m.attached_object.class}"
        end
        if user_module?(m)
          @mods[m] ||= @mods.size
          return [:user, @mods[m]]
        end
        [:path, m.name || raise(Unimageable, "an anonymous class of a library")]
      end

      # Methods, constants and ancestry: of user modules all, of library modules what user code added. Modules
      # reached while dumping these are done too, until none is left.
      def code
        out = []
        queue = library_modules.map { [_1, false] }
        loop do
          @mods.each_key { |u| queue.push([u, true], [u.singleton_class, true]) unless @done[u] }
          break if queue.empty?

          m, own = queue.shift
          next if @done[m]

          @done[m] = true
          target = target_of(m) or next
          list = methods_of(m, own)
          consts = constants_of(m, own)
          anc = ancestry(m)
          out << [target, list, consts, anc] unless list.empty? && consts.empty? && anc.values.all?(&:empty?)
        end
        out
      end

      def target_of(m)
        return [:main_singleton] if m.equal?(@main.singleton_class)

        if m.singleton_class?
          owner = m.attached_object
          return owner.is_a?(Module) && (ref = mod_ref(owner)) ? [:singleton_of, ref] : nil
        end
        @mods.key?(m) ? mod_ref(m) : (m.name && [:path, m.name])
      rescue Unimageable
        nil
      end

      # Library modules reachable through constants from Object, their singleton classes, and main's.
      def library_modules
        seen = {}.compare_by_identity
        queue = [Object]
        list = [@main.singleton_class]
        while (m = queue.shift)
          next if seen[m]

          seen[m] = true
          if user_module?(m)
            mod_ref(m)
          else
            list << m << m.singleton_class
          end
          m.constants(false).each do |c|
            next if m.autoload?(c)

            v = Image.const_value(m, c)
            queue << v if v.is_a?(Module) && !v.singleton_class?
          rescue NameError, LoadError
            nil
          end
        end
        list
      end

      def methods_of(m, own)
        { public: m.public_instance_methods(false), protected: m.protected_instance_methods(false),
          private: m.private_instance_methods(false) }.flat_map do |visibility, names|
          names.filter_map do |name|
            um = m.instance_method(name)
            next unless um.owner.equal?(m)
            next unless own || (changed_method?(m, name, um) && Image.user_path?(um.source_location&.first))

            guard("#{m.inspect}##{name}") { method_entry(name, um)&.merge("visibility" => visibility) }
          end
        end
      end

      def changed_method?(m, name, um)
        was = Image.baseline.methods.dig(m, name)
        was.nil? || was != um
      end

      def method_entry(name, um)
        kind, extra, nesting = Image.method_info(um)
        return { "name" => name, "alias" => um.original_name } if um.original_name != name

        case kind
        when :iseq
          raise Unimageable, "its source is not the box's" unless Image.user_path?(um.source_location&.first)

          file, line = um.source_location
          { "name" => name, "def" => Image.def_source(um), "file" => file, "line" => line,
            "nesting" => nesting.map { mod_ref(_1) } }
        when :bmethod then { "name" => name, "proc" => enc(extra) }
        when :attr_reader, :attr_writer
          file, line = um.source_location
          { "name" => name, kind.to_s => extra.to_s.delete_prefix("@"), "file" => file, "line" => line }
        when :alias then { "name" => name, "alias" => extra }
        end
      end

      # [name, value, [file, line]] of the constants the box's code set in m.
      def constants_of(m, own)
        m.constants(false).filter_map do |c|
          next if m.autoload?(c)

          place = Image.const_place(m, c)
          next unless place || own

          v = m.const_get(c, false)
          was = Image.baseline.constants[m]
          next if !own && was&.key?(c) && was[c].equal?(v)
          next if v.is_a?(Module) && user_module?(v) && v.name == (m.equal?(Object) ? c.to_s : "#{m.name}::#{c}")

          guard("#{m.equal?(Object) ? '' : "#{m.name}::"}#{c}") { [c, enc(v), place] }
        end
      end

      def ancestry(m)
        anc = m.ancestors
        i = anc.index(m)
        stop = m.is_a?(Class) && m.superclass ? anc.index(m.superclass) : anc.size
        pick = ->(list) { list.select { !_1.is_a?(Class) && user_module?(_1) }.map { mod_ref(_1) } }
        { "prepend" => pick.(anc[0...i]), "include" => pick.(anc[(i + 1)...stop]) }
      end

      def module_entry(m)
        parent, _, base = m.name.to_s.rpartition("::")
        {
          "index" => @mods[m], "kind" => m.is_a?(Class) ? "class" : "module", "base" => m.name && base,
          "parent" => parent.empty? ? nil : mod_ref(Object.const_get(parent)),
          "place" => m.name && Image.const_place(parent.empty? ? Object : Object.const_get(parent), base),
          "superclass" => m.is_a?(Class) && ![Struct, Data].include?(m.superclass) ? mod_ref(m.superclass) : nil,
          "struct" => m.is_a?(Class) && m.superclass.equal?(Struct) ? [m.members, m.keyword_init?] : nil,
          "data" => m.is_a?(Class) && m.superclass.equal?(Data) ? m.members : nil,
          "ivars" => roots(m.instance_variables.to_h { [_1, m.instance_variable_get(_1)] }, "#{m.inspect}."),
        }
      end
    end

    class Loader
      def initialize(bytes, binding)
        @image = LOAD.(bytes)
        raise ArgumentError, "not a box image of version #{VERSION}" unless @image["version"] == VERSION

        @top = binding
        @main = binding.receiver
        @entries = @image["modules"].to_h { [_1["index"], _1] }
        @objs = {}
        @making = {}
        @mods = {}
        @envs = {}
        @later = []
        @failed = []
        @frozen = []
        @stale = {}
      end

      # Returns what could not be made again, as [what, error] pairs.
      def load
        @image["features"].each do |f|
          require f
        rescue LoadError
          nil
        end
        @image["locals"].each_key { @top.local_variable_set(_1, nil) } # before code that names them is compiled
        @entries.each_value { make_module(_1) }
        @image["code"].each { |target, _, _, anc| ancestry(mod(target), anc) }
        check_classes
        @image["nodes"].each_index do |i|
          obj(i) unless @stale.key?(i)
        rescue StandardError => e
          @stale[i] = "#{e.class}: #{e.message}"
        end
        spread_stale
        @image["nodes"].each_with_index { |n, i| fill(@objs[i], n) unless @stale.key?(i) }
        @later.each { |binding, name, v| root("local #{name}") { binding.local_variable_set(name, dec(v)) } }
        @image["code"].each { |target, list, _, _| define_all(mod(target), list.reject { late?(_1) }) }
        @image["code"].each { |target, list, _, _| define_all(mod(target), list.select { late?(_1) }) }
        @image["code"].each { |target, _, consts, _| consts.each { |c, v, place| root("#{mod(target).inspect}::#{c}") { set_const(mod(target), c, dec(v), place) } } }
        @entries.each_value { |e| e["ivars"].each { |n, v| root(n.to_s) { @mods[e["index"]].instance_variable_set(n, dec(v)) } } }
        @image["ivars"].each { |n, v| root(n.to_s) { @main.instance_variable_set(n, dec(v)) } }
        @image["locals"].each { |n, v| root("local #{n}") { @top.local_variable_set(n, dec(v)) } }
        @frozen.each(&:freeze)
        @failed
      end

      private

      def late?(entry) = entry.key?("alias") || entry.key?("proc")

      def mod(ref)
        case ref[0]
        when :user then make_module(@entries.fetch(ref[1]))
        when :path then Object.const_get(ref[1])
        when :main_singleton then @main.singleton_class
        when :singleton_of then mod(ref[1]).singleton_class
        end
      end

      def make_module(entry)
        return @mods[entry["index"]] if @mods.key?(entry["index"])

        m =
          if entry["struct"] then Struct.new(*entry["struct"][0], keyword_init: entry["struct"][1])
          elsif entry["data"] then Data.define(*entry["data"])
          elsif entry["kind"] == "class" then Class.new(entry["superclass"] ? mod(entry["superclass"]) : Object)
          else Module.new
          end
        @mods[entry["index"]] = m
        set_const(entry["parent"] ? mod(entry["parent"]) : Object, entry["base"], m, entry["place"]) if entry["base"]
        m
      end

      def ancestry(m, data)
        data["include"].reverse_each { |r| m.include(mod(r)) unless m.include?(mod(r)) }
        data["prepend"].reverse_each { |r| m.prepend(mod(r)) unless m.ancestors.include?(mod(r)) }
      end

      # Sets the constant by code at the place the box's code set it, so that it is still the box's own there.
      # A root (a local, an instance variable, a constant) whose value is stale is not set, and is named in failed.
      def root(what)
        yield
      rescue Stale => e
        @failed << [what, e.message]
      end

      KINDS = { str: String, ary: Array, hash: Hash, struct: Struct, data: Data }.freeze

      # Marks the values whose class is gone, or no longer of the kind the image holds them as: a class may have been
      # redefined since the image was made (by code loaded at boot, say).
      def check_classes
        @image["nodes"].each_with_index do |n, i|
          ref = case n[0]
                when :str, :ary then n[3]
                when :hash then n[6]
                when :struct, :data, :obj then n[1]
                end
          next unless ref

          k = mod(ref)
          base = KINDS[n[0]]
          fits = k.is_a?(Class) && (base ? k <= base : KINDS.values.none? { k <= _1 })
          @stale[i] = "#{ref[0] == :path ? ref[1] : k.inspect} is no longer #{base ? "a kind of #{base}" : 'a plain class'}" unless fits
        rescue NameError => e
          @stale[i] = e.message
        end
        spread_stale
      end

      # A value that holds a stale one is stale too.
      def spread_stale
        parents = Hash.new { |h, k| h[k] = [] }
        @image["nodes"].each_with_index { |n, i| children(n).each { parents[_1] << i } }
        queue = @stale.keys
        until queue.empty?
          j = queue.shift
          parents[j].each do |p|
            next if @stale.key?(p)

            @stale[p] = @stale[j]
            queue << p
          end
        end
      end

      def children(n)
        refs = case n[0]
               when :ary, :set then n[1]
               when :hash then [*n[1], n[2], n[3]]
               when :struct then [*n[2], *n[4].map { |_, v| v }]
               when :obj then n[2].map { |_, v| v }
               when :data then n[2].values
               when :range then [n[1], n[2]]
               else []
               end
        refs.filter_map { _1[0] if _1.is_a?(Array) && _1[0] }
      end

      def set_const(m, name, value, place)
        name = name.to_s
        raise ArgumentError, "not a constant name: #{name}" unless name.match?(/\A[A-Z]\w*\z/)

        m.send(:remove_const, name) if m.const_defined?(name, false)
        return m.const_set(name, value) unless place

        STACK.push(value)
        m.module_eval("#{name} = ::Ruby::Box::Image::STACK.last", *place)
      ensure
        STACK.pop if place
      end

      # --- values ------------------------------------------------------------------------------------------------

      def dec(v)
        return v unless v.is_a?(Array)
        raise Stale, @stale[v[0]] if v[0] && @stale.key?(v[0])
        return obj(v[0]) if v[0]

        @frozen << v[1] if v[2]
        v[1]
      end

      # Node i's object: containers are made empty here and filled later; immutable ones whole, when first needed.
      def obj(i)
        return @objs[i] if @objs.key?(i)

        n = @image["nodes"][i]
        @objs[i] =
          case n[0]
          when :main then @main
          when :mod then mod(n[1])
          when :str then (n[3] ? mod(n[3]).allocate.replace(n[1]) : n[1].dup).tap { @frozen << _1 if n[2] }
          when :ary then n[3] ? mod(n[3]).allocate : []
          when :hash then n[6] ? mod(n[6]).allocate : {}
          when :set then Set.new
          when :struct, :obj then mod(n[1]).allocate
          when :leaf then LOAD.(n[1])
          when :symproc then n[1].to_proc
          when :range then Range.new(dec(n[1]), dec(n[2]), n[3])
          when :data then mod(n[1]).new(**n[2].transform_values { dec(_1) })
          when :proc then make_proc(i, n)
          end
      end

      def fill(o, n)
        case n[0]
        when :ary then o.concat(n[1].map { dec(_1) })
        when :hash
          o.compare_by_identity if n[4]
          n[1].each_slice(2) { |k, v| o[dec(k)] = dec(v) }
          n[3] ? o.default_proc = dec(n[3]) : o.default = dec(n[2])
        when :set then n[1].each { o << dec(_1) }
        when :struct
          n[2].each_with_index { |v, j| o[j] = dec(v) }
          n[4].each { |k, v| o.instance_variable_set(k, dec(v)) }
        when :obj then n[2].each { |k, v| o.instance_variable_set(k, dec(v)) }
        else return
        end
        @frozen << o if n[{ ary: 2, hash: 5, set: 2, struct: 3, obj: 3 }[n[0]]]
      end

      # Evaluates code (read from STACK, never quoted) inside the lexical nesting mods (outermost first): only a
      # string module_eval opens a lexical scope, so the evaluations are nested strings.
      def eval_in(mods, payload)
        STACK.push([mods, payload])
        level = STACK.size - 1
        code = "::Ruby::Box::Image::STACK[#{level}][1].call(::Kernel.binding)"
        mods.each_index.reverse_each { |j| code = "::Ruby::Box::Image::STACK[#{level}][0][#{j}].module_eval(#{code.dump})" }
        @top.eval(code)
      ensure
        STACK.pop
      end

      SCOPE = :__box_image_scope__

      # A binding with receiver as self, nesting (innermost first) as its lexical modules, and no locals around it:
      # the body of a singleton method defined inside the nesting.
      def scope(nesting, receiver)
        STACK.push(receiver)
        level = STACK.size - 1
        eval_in(nesting.map { mod(_1) }.reverse, ->(b) { b.eval("def (::Ruby::Box::Image::STACK[#{level}]).#{SCOPE} = ::Kernel.binding") })
        receiver.__send__(SCOPE)
      ensure
        STACK.delete_at(level) if level
        receiver.singleton_class.send(:remove_method, SCOPE) if receiver.singleton_class.method_defined?(SCOPE, false) ||
                                                                receiver.singleton_class.private_method_defined?(SCOPE, false)
      end

      # The binding for a chain of environments, innermost first; the outermost sits on the top level (anchored)
      # or in a scope with the proc's self and nesting.
      def env_binding(ids, anchored, receiver, nesting)
        key = [ids, anchored]
        return @envs[key] if @envs.key?(key)

        _, names, values = @image["envs"].find { _1[0] == ids[0] }
        # Declared as the block's own locals, so that a local of the same name further out is not the one set.
        pairs = names.zip(values).select { |n, _| n.match?(/\A[[:lower:]_][[:word:]]*\z/) && !n.match?(/\A_[1-9]\z/) }
        code = "::Kernel.proc { #{pairs.empty? ? '' : "|;#{pairs.map(&:first).join(', ')}|"} ::Kernel.binding }.call"
        outer =
          if ids.size > 1 then env_binding(ids[1..], anchored, receiver, nesting).eval(code)
          elsif anchored then @top.eval(code)
          else scope(nesting, receiver) # a method's body: nothing further out
          end
        pairs.each do |n, v|
          if v.is_a?(Array) && v[0] && @image["nodes"][v[0]][0] == :proc && !@objs.key?(v[0])
            outer.local_variable_set(n, nil)
            @later << [outer, n, v]
          else
            outer.local_variable_set(n, dec(v))
          end
        end
        @envs[key] = outer
      end

      def make_proc(i, n)
        _, source, file, line, envs, anchored, receiver, nesting = n
        return @making[i] if @making.key?(i)

        @making[i] = nil
        binding =
          if envs.empty? && anchored then @top
          elsif envs.empty? then scope(nesting, dec(receiver))
          else env_binding(envs, anchored, dec(receiver), nesting)
          end
        binding.eval(source, file, line)
      rescue StandardError, ScriptError => e
        @failed << ["a proc at #{file}:#{line}", "#{e.class}: #{e.message}"]
        nil
      end

      # --- methods -------------------------------------------------------------------------------------------------

      def define_all(m, list)
        list.each do |e|
          define(m, e)
          m.send(e["visibility"], e["name"])
        rescue StandardError, ScriptError => ex
          @failed << ["#{m.inspect}##{e['name']}", "#{ex.class}: #{ex.message}"]
        end
      end

      def define(m, e)
        if e["def"]
          nesting = e["nesting"].map { mod(_1) }
          nesting.unshift(m) unless nesting.first.equal?(m)
          eval_in(nesting.reverse, ->(b) { b.eval(e["def"], e["file"], e["line"]) })
        elsif e["proc"] then m.send(:define_method, e["name"], dec(e["proc"]))
        elsif (kind = %w[attr_reader attr_writer].find { e.key?(_1) })
          raise ArgumentError, "not an attribute name" unless e[kind].match?(/\A[a-z_A-Z]\w*\z/)

          m.module_eval("#{kind} :#{e[kind]}", *[e["file"], e["line"]].compact)
        elsif e["alias"] then m.send(:alias_method, e["name"], e["alias"])
        end
      end
    end
  end
end
