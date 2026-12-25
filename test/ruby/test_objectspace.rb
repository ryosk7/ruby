# frozen_string_literal: false
require 'test/unit'

class TestObjectSpace < Test::Unit::TestCase
  def test_count_objects
    h = {}
    ObjectSpace.count_objects(h)
    assert_kind_of(Hash, h)
    assert_empty(h.keys.delete_if {|x| x.is_a?(Symbol) || x.is_a?(Integer) })
    assert_empty(h.values.delete_if {|x| x.is_a?(Integer) })

    h = ObjectSpace.count_objects
    assert_kind_of(Hash, h)
    assert_empty(h.keys.delete_if {|x| x.is_a?(Symbol) || x.is_a?(Integer) })
    assert_empty(h.values.delete_if {|x| x.is_a?(Integer) })

    assert_raise(TypeError) { ObjectSpace.count_objects(1) }

    h0 = {:T_FOO=>1000}
    h = ObjectSpace.count_objects(h0)
    assert_same(h0, h)
    assert_equal(0, h0[:T_FOO])
  end

  def test_finalizer
    assert_in_out_err(["-e", <<-END], "", %w(:ok :ok :ok), [])
      a = []
      ObjectSpace.define_finalizer(a) { p :ok }
      b = a.dup
      ObjectSpace.define_finalizer(a) { p :ok }
      !b
    END

    assert_in_out_err(["-e", <<~RUBY], "", %w(:ok :ok), [], timeout: 60)
      a = Object.new
      ObjectSpace.define_finalizer(a) { p :ok }

      1_000_000.times do
        o = Object.new
        ObjectSpace.define_finalizer(o) { }
      end

      b = Object.new
      ObjectSpace.define_finalizer(b) { p :ok }
    RUBY

    assert_raise(ArgumentError) { ObjectSpace.define_finalizer([], Object.new) }

    code = proc do |priv|
      <<-"CODE"
      fin = Object.new
      class << fin
        #{priv}def call(id)
          puts "finalized"
        end
      end
      ObjectSpace.define_finalizer([], fin)
      CODE
    end
    assert_in_out_err([], code[""], ["finalized"])
    assert_in_out_err([], code["private "], ["finalized"])
    c = EnvUtil.labeled_class("C\u{3042}").new
    o = Object.new
    assert_raise_with_message(ArgumentError, /C\u{3042}/) {
      ObjectSpace.define_finalizer(o, c)
    }
  end

  def test_finalizer_copy
    assert_in_out_err(["-e", <<~'RUBY'], "", %w(:ok), [])
      def fin
        ids = Set.new
        ->(id) { puts "object_id (#{id}) reused" unless ids.add?(id) }
      end

      OBJ = Object.new
      ObjectSpace.define_finalizer(OBJ, fin)
      OBJ.freeze

      10.times do
        OBJ.clone
      end

      p :ok
    RUBY
  end

  def test_finalizer_with_super
    assert_in_out_err(["-e", <<-END], "", %w(:ok), [])
      class A
        def foo
        end
      end

      class B < A
        def foo
          1.times { super }
        end
      end

      class C
        module M
        end

        FINALIZER = proc do
          M.module_eval(__FILE__, "", __LINE__) do
          end
        end

        def define_finalizer
          ObjectSpace.define_finalizer(self, FINALIZER)
        end
      end

      class D
        def foo
          B.new.foo
        end
      end

      C::M.singleton_class.send :define_method, :module_eval do |src, id, line|
      end

      GC.stress = true
      10.times do
        C.new.define_finalizer
        D.new.foo
      end

      p :ok
    END
  end

  def test_exception_in_finalizer
    assert_in_out_err([], "#{<<~"begin;"}\n#{<<~'end;'}", [], /finalizing \(RuntimeError\)/)
    begin;
      ObjectSpace.define_finalizer(Object.new) {raise "finalizing"}
    end;
  end

  def test_finalizers_after_exception_in_finalizer
    assert_in_out_err([], "#{<<~"begin;"}\n#{<<~'end;'}", %w(c1 c2 c3), /finalizing c1.*finalizing c2/m)
    begin;
      c1 = proc { puts "c1"; raise "finalizing c1" }
      c2 = proc { puts "c2"; raise "finalizing c2" }
      c3 = proc { puts "c3" }
      tap do
        obj = Object.new
        ObjectSpace.define_finalizer(obj, c1)
        ObjectSpace.define_finalizer(obj, c2)
        ObjectSpace.define_finalizer(obj, c3)
      end
    end;
  end

  def test_finalizer_thread_raise
    EnvUtil.without_gc do
      fzer = proc do |id|
        sleep 0.2
      end
      2.times do
        o = Object.new
        ObjectSpace.define_finalizer(o, fzer)
      end

      my_error = Class.new(RuntimeError)
      begin
        main_th = Thread.current
        Thread.new do
          sleep 0.1
          main_th.raise(my_error)
        end
        GC.start
        sleep(10)
        assert(false)
      rescue my_error
      end
    end
  end

  def test_each_object
    klass = Class.new
    new_obj = klass.new

    found = []
    count = ObjectSpace.each_object(klass) do |obj|
      found << obj
    end
    assert_equal(1, count)
    assert_equal(1, found.size)
    assert_same(new_obj, found[0])
  end

  def test_each_object_enumerator
    klass = Class.new
    new_obj = klass.new

    found = []
    counter = ObjectSpace.each_object(klass)
    assert_equal(1, counter.each {|obj| found << obj})
    assert_equal(1, found.size)
    assert_same(new_obj, found[0])
  end

  def test_each_object_no_garbage
    assert_separately([], <<-End)
    GC.disable
    eval('begin; 1.times{}; rescue; ensure; end')
    arys = []
    ObjectSpace.each_object(Array){|ary|
      arys << ary
    }
    GC.enable
    arys.each{|ary|
      begin
        assert_equal(String, ary.inspect.class) # should not cause SEGV
      rescue RuntimeError
        # rescue "can't modify frozen File" error.
      end
    }
    End
  end

  def test_each_object_recursive_key
    assert_normal_exit(<<-'end;', '[ruby-core:66742] [Bug #10579]')
      h = {["foo"]=>nil}
      p Thread.current[:__recursive_key__]
    end;
  end

  def test_each_object_singleton_class
    assert_separately([], <<-End)
      class C
        class << self
          $c = self
        end
      end

      exist = false
      ObjectSpace.each_object(Class){|o|
        exist = true if $c == o
      }
      assert(exist, 'Bug #11360')
    End

    klass = Class.new
    instance = klass.new
    sclass = instance.singleton_class
    meta = klass.singleton_class
    assert_kind_of(meta, sclass)
    assert_include(ObjectSpace.each_object(meta).to_a, sclass)
  end

  def test_each_object_skips_block_param_proxy
    assert_separately([], <<-End)
      def m(&b) = b.call
      assert_equal(1, m { 1 })

      proxy_methods = [:===, :[], :call, :yield]

      leaked = ObjectSpace.each_object(Object).select { |o| o.singleton_methods.sort == proxy_methods }
      assert_empty(leaked)

      leaked = ObjectSpace.each_object(Class).select { |k| k.singleton_class? && k.instance_methods(false).sort == proxy_methods }
      assert_empty(leaked)

      assert_equal(2, m { 2 })
    End
  end

  def test_each_object_with_allocation
    assert_normal_exit(<<-End)
      list = []
      ObjectSpace.each_object { |o| list << Object.new }
    End
  end

  def test_watch_writes
    a = [1, [2, 3]]
    h = { "k" => +"v" }
    s = +"str"
    klass = Class.new { def initialize = @v = 1; attr_writer :v; def bump = @v = 2 }
    c = klass.new
    o = Struct.new(:x).new([1])
    set = Set[1]
    frozen = [1].freeze
    untouched = [+"u"]
    written = ObjectSpace.watch_writes([a, h, s, c, o, set, frozen, untouched]) do
      a[1] << 4; h["k"] << "w"; s.upcase!; c.bump; o.x << 2; set << 2
      untouched.dup << 1; untouched.first.dup << "x"
    end
    assert_equal [true, true, true, true, true, true, false, false], written
    assert_equal [true], ObjectSpace.watch_writes([c]) { c.v = 3 }
    assert_equal [true], ObjectSpace.watch_writes([a]) { GC.start; a << 9 }
    assert_equal [false], ObjectSpace.watch_writes([a]) { }
    assert_equal [true], ObjectSpace.watch_writes([a]) { a << 1; a << 2 }
    assert_raise(RuntimeError) { ObjectSpace.watch_writes([a]) { ObjectSpace.watch_writes([h]) { } } }
    assert_equal [true], ObjectSpace.watch_writes([h]) { h["n"] = 1 }
  end

  def test_watch_writes_does_not_count_a_string_used_as_a_key
    makers = {
      embedded: proc { +"" << "ab" * 3 },
      heap: proc { "ab" * 3000 },
      spare_capacity: proc { ("ab" * 6000).tap {|s| s << "x"; s.slice!(2000..) } },
    }
    reads = proc {|s| {s => 1}; [s].group_by {|x| x }; -s; Set[s] }
    makers.each do |name, make|
      s = make.()
      assert_equal [false], ObjectSpace.watch_writes([s]) { reads.(s) }, name
      s = make.()
      assert_equal [true], ObjectSpace.watch_writes([s]) { reads.(s); s.setbyte(0, 90) }, "#{name}, written after it was a key"
      s = make.()
      assert_equal [true], ObjectSpace.watch_writes([s]) { s << "z"; reads.(s) }, "#{name}, written before"
      assert_equal make.() + "z", s
    end
  end

  def test_watch_writes_in_ractors
    assert_ractor(<<~'RUBY')
      ready = Ractor::Port.new
      ractors = 2.times.map do
        Ractor.new(ready) do |ready|
          written = [1]
          ObjectSpace.watch_writes([written, [2]]) { ready << true; Ractor.receive; written << 2 }
        end
      end
      2.times { ready.receive } # both watch at once
      ractors.each { it.send(nil) }
      assert_equal [[true, false], [true, false]], ractors.map(&:value)
    RUBY
  end

end
