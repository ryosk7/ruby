# frozen_string_literal: true

require 'test/unit'
require 'rbconfig'
require 'tempfile'

class TestBox < Test::Unit::TestCase
  EXPERIMENTAL_WARNING_LINE_PATTERNS = [
    /#{RbConfig::CONFIG["ruby_install_name"] || "ruby"}(\.exe)?: warning: Ruby::Box is experimental, and the behavior may change in the future!/,
    %r{See https://docs.ruby-lang.org/en/(master|\d\.\d)/Ruby/Box.html for known issues, etc.}
  ]
  ENV_ENABLE_BOX = {'RUBY_BOX' => '1', 'TEST_DIR' => __dir__}

  def setup
    @box = nil
    @dir = __dir__
  end

  def teardown
    @box = nil
  end

  def setup_box
    pend unless Ruby::Box.enabled?
    @box = Ruby::Box.new
  end

  def test_box_availability_in_default
    assert_separately(['RUBY_BOX'=>nil], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      assert_nil ENV['RUBY_BOX']
      assert_not_predicate Ruby::Box, :enabled?
    end;
  end

  def test_box_availability_when_enabled
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      assert_equal '1', ENV['RUBY_BOX']
      assert_predicate Ruby::Box, :enabled?
    end;
  end

  def test_current_box_in_main
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      assert_equal Ruby::Box.main, Ruby::Box.current
      assert_predicate Ruby::Box.main, :main?
    end;
  end

  def test_require_rb_separately
    setup_box

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }

    @box.require(File.join(__dir__, 'box', 'a.1_1_0'))

    assert_not_nil @box::BOX_A
    assert_not_nil @box::BOX_B
    assert_equal "1.1.0", @box::BOX_A::VERSION
    assert_equal "yay 1.1.0", @box::BOX_A.new.yay
    assert_equal "1.1.0", @box::BOX_B::VERSION
    assert_equal "yay_b1", @box::BOX_B.yay

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }
  end

  def test_require_relative_rb_separately
    setup_box

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }

    @box.require_relative('box/a.1_1_0')

    assert_not_nil @box::BOX_A
    assert_not_nil @box::BOX_B
    assert_equal "1.1.0", @box::BOX_A::VERSION
    assert_equal "yay 1.1.0", @box::BOX_A.new.yay
    assert_equal "1.1.0", @box::BOX_B::VERSION
    assert_equal "yay_b1", @box::BOX_B.yay

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }
  end

  def test_load_separately
    setup_box

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }

    @box.load(File.join(__dir__, 'box', 'a.1_1_0.rb'))

    assert_not_nil @box::BOX_A
    assert_not_nil @box::BOX_B
    assert_equal "1.1.0", @box::BOX_A::VERSION
    assert_equal "yay 1.1.0", @box::BOX_A.new.yay
    assert_equal "1.1.0", @box::BOX_B::VERSION
    assert_equal "yay_b1", @box::BOX_B.yay

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }
  end

  def test_box_in_box
    setup_box

    assert_raise(NameError) { BOX1 }
    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }

    @box.require_relative('box/box')

    assert_not_nil @box::BOX1
    assert_not_nil @box::BOX1::BOX_A
    assert_not_nil @box::BOX1::BOX_B
    assert_equal "1.1.0", @box::BOX1::BOX_A::VERSION
    assert_equal "yay 1.1.0", @box::BOX1::BOX_A.new.yay
    assert_equal "1.1.0", @box::BOX1::BOX_B::VERSION
    assert_equal "yay_b1", @box::BOX1::BOX_B.yay

    assert_raise(NameError) { BOX1 }
    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }
  end

  def test_require_rb_2versiobox
    setup_box

    assert_raise(NameError) { BOX_A }

    @box.require(File.join(__dir__, 'box', 'a.1_2_0'))
    assert_equal "1.2.0", @box::BOX_A::VERSION
    assert_equal "yay 1.2.0", @box::BOX_A.new.yay

    n2 = Ruby::Box.new
    n2.require(File.join(__dir__, 'box', 'a.1_1_0'))
    assert_equal "1.1.0", n2::BOX_A::VERSION
    assert_equal "yay 1.1.0", n2::BOX_A.new.yay

    # recheck @box is not affected by the following require
    assert_equal "1.2.0", @box::BOX_A::VERSION
    assert_equal "yay 1.2.0", @box::BOX_A.new.yay

    assert_raise(NameError) { BOX_A }
  end

  def test_raising_errors_in_require
    setup_box

    assert_raise(RuntimeError, "Yay!") { @box.require(File.join(__dir__, 'box', 'raise')) }
    assert_include Ruby::Box.current.inspect, "main"
  end

  def test_class_variables_in_root_are_invisible_in_other_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "here = '#{__dir__}'; #{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      Ruby::Box.root.eval(<<~RUBY)
        module M
          @@x = 1
        end

        class A
          include M
        end

        class B < A
        end
      RUBY

      code = <<~REPRO
        class ::B
          @@x += 1
        end
      REPRO

      b1 = Ruby::Box.new
      assert_raise(NameError, "uninitialized class variable @@x in B") {
        b1.eval(code)
      }
    end;
  end

  def test_autoload_in_box
    setup_box

    assert_raise(NameError) { BOX_A }

    @box.require_relative('box/autoloading')
    # autoloaded A is visible from global
    assert_equal '1.1.0', @box::BOX_A::VERSION

    assert_raise(NameError) { BOX_A }

    # autoload trigger BOX_B::BAR is valid even from global
    assert_equal 'bar_b1', @box::BOX_B::BAR

    assert_raise(NameError) { BOX_A }
    assert_raise(NameError) { BOX_B }
  end

  def test_autoload_dispatches_prepended_require
    # Autoload must go through the `Kernel#require` decorations (Zeitwerk, RubyGems, etc.)
    # of the box that registered the autoload, not `Ruby::Box#require` directly.
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      FEATURE = "/nonexistent/virtual_feature"
      module Decor
        def require(path)
          if path == FEATURE
            Object.const_set(:AutoloadedFromDecorator, Module.new)
            return true
          end
          super
        end
      end
      Kernel.prepend(Decor)
      Object.autoload(:AutoloadedFromDecorator, FEATURE)
      assert_kind_of Module, AutoloadedFromDecorator
    end;
  end

  def test_autoload_dispatches_prepended_require_of_the_registered_box
    # Even when the autoload is triggered from outside, it must be dispatched to the
    # (decorated) `Kernel#require` of the box that registered the autoload.
    # --enable=gems because Kernel.prepend in a box without RubyGems has a separate
    # ancestry ordering problem, and assert_separately runs with --disable=gems.
    assert_in_out_err([ENV_ENABLE_BOX, "--enable=gems"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
      begin;
        box = Ruby::Box.new
        box.eval(<<~RUBY)
          FEATURE = "/nonexistent/box_virtual_feature"
          module BoxDecor
            def require(path)
              if path == FEATURE
                Holder.const_set(:Virtual, "decorated in \#{Ruby::Box.current.inspect}")
                return true
              end
              super
            end
          end
          Kernel.prepend(BoxDecor)
          module Holder
            autoload :Virtual, FEATURE
          end
        RUBY
        puts box::Holder::Virtual
      end;
      assert_equal 1, output.size
      assert_match(/\Adecorated in #<Ruby::Box:\d+,user/, output.first)
    end
  end

  def test_autoload_of_the_same_name_registered_in_two_boxes
    # Each box has its own autoload table, as it has its own constant table.
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |dir|
        %w[1 2].each do |n|
          File.write("#{dir}/foo#{n}.rb", "module Ruby; BoxAutoloadTest = [#{n}, Ruby::Box.current]; end")
        end
        b1 = Ruby::Box.new
        b2 = Ruby::Box.new
        b1.eval("Ruby.autoload(:BoxAutoloadTest, #{"#{dir}/foo1.rb".dump})")
        b2.eval("Ruby.autoload(:BoxAutoloadTest, #{"#{dir}/foo2.rb".dump})")
        assert_equal("#{dir}/foo1.rb", b1.eval("Ruby.autoload?(:BoxAutoloadTest)"))
        assert_equal([1, b1], b1.eval("Ruby::BoxAutoloadTest"))
        assert_equal([2, b2], b2.eval("Ruby::BoxAutoloadTest"))
      end
    end;
  end

  def test_autoload_registered_in_master_box
    # Ruby::Prism is autoloaded in the master box, and shared by all boxes like
    # builtin classes, regardless of which box triggers it.
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      omit "Ruby::Prism is not autoloaded" unless Ruby.autoload?(:Prism)
      module Ruby; BOX_TEST = 1; end # the main box has its own copy of Ruby
      b1 = Ruby::Box.new
      b2 = Ruby::Box.new
      node = b1.eval("Ruby::Prism::Node")
      assert_equal("constant", defined?(Ruby::Prism))
      assert_same(node, b2.eval("Ruby::Prism::Node"))
      assert_same(node, Ruby::Prism::Node)
      assert_same(node, Ruby::Box.root.eval("Ruby::Prism::Node"))
      assert_same(node, Ruby::Box.new.eval("Ruby::Prism::Node"))
      assert_nil(Ruby.autoload?(:Prism))
    end;
  end

  def test_continuous_top_level_method_in_a_box
    setup_box

    @box.require_relative('box/define_toplevel')
    @box.require_relative('box/call_toplevel')

    assert_raise(NameError) { foo }
  end

  def test_top_level_methods_in_box
    pend # TODO: fix loading/current box detection
    setup_box
    @box.require_relative('box/top_level')
    assert_equal "yay!", @box::Foo.foo
    assert_raise(NameError) { yaaay }
    assert_equal "foo", @box::Bar.bar
    assert_raise_with_message(RuntimeError, "boooo") { @box::Baz.baz }
  end

  def test_proc_defined_in_box_refers_module_in_box
    setup_box

    # require_relative dosn't work well in assert_separately even with __FILE__ and __LINE__
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "here = '#{__dir__}'; #{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box1 = Ruby::Box.new
      box1.require("#{here}/box/proc_callee")
      proc_v = box1::Foo.callee
      assert_raise(NameError) { Target }
      assert box1::Target
      assert_equal "fooooo", proc_v.call # refers Target in the box box1
      box1.require("#{here}/box/proc_caller")
      assert_equal "fooooo", box1::Bar.caller(proc_v)

      box2 = Ruby::Box.new
      box2.require("#{here}/box/proc_caller")
      assert_raise(NameError) { box2::Target }
      assert_equal "fooooo", box2::Bar.caller(proc_v) # refers Target in the box box1
    end;
  end

  def test_proc_defined_globally_refers_global_module
    setup_box

    # require_relative dosn't work well in assert_separately even with __FILE__ and __LINE__
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "here = '#{__dir__}'; #{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require("#{here}/box/proc_callee")
      def Target.foo
        "yay"
      end
      proc_v = Foo.callee
      assert Target
      assert_equal "yay", proc_v.call # refers global Foo
      box1 = Ruby::Box.new
      box1.require("#{here}/box/proc_caller")
      assert_equal "yay", box1::Bar.caller(proc_v)

      box2 = Ruby::Box.new
      box2.require("#{here}/box/proc_callee")
      box2.require("#{here}/box/proc_caller")
      assert_equal "fooooo", box2::Foo.callee.call
      assert_equal "yay", box2::Bar.caller(proc_v) # should refer the global Target, not Foo in box2
    end;
  end

  def test_instance_variable
    setup_box

    @box.require_relative('box/instance_variables')

    assert_equal [], String.instance_variables
    assert_equal [:@str_ivar1, :@str_ivar2], @box::StringDelegatorObj.instance_variables
    assert_equal 111, @box::StringDelegatorObj.str_ivar1
    assert_equal 222, @box::StringDelegatorObj.str_ivar2
    assert_equal 222, @box::StringDelegatorObj.instance_variable_get(:@str_ivar2)

    @box::StringDelegatorObj.instance_variable_set(:@str_ivar3, 333)
    assert_equal 333, @box::StringDelegatorObj.instance_variable_get(:@str_ivar3)
    @box::StringDelegatorObj.remove_instance_variable(:@str_ivar1)
    assert_nil @box::StringDelegatorObj.str_ivar1
    assert_equal [:@str_ivar2, :@str_ivar3], @box::StringDelegatorObj.instance_variables

    assert_equal [], String.instance_variables
  end

  def test_methods_added_in_box_are_invisible_globally
    setup_box

    @box.require_relative('box/string_ext')

    assert_equal "yay", @box::Bar.yay

    assert_raise(NoMethodError){ String.new.yay }
  end

  def test_continuous_method_definitions_in_a_box
    setup_box

    @box.require_relative('box/string_ext')
    assert_equal "yay", @box::Bar.yay

    @box.require_relative('box/string_ext_caller')
    assert_equal "yay", @box::Foo.yay

    @box.require_relative('box/string_ext_calling')
  end

  def test_methods_added_in_box_later_than_caller_code
    setup_box

    @box.require_relative('box/string_ext_caller')
    @box.require_relative('box/string_ext')

    assert_equal "yay", @box::Bar.yay
    assert_equal "yay", @box::Foo.yay
  end

  def test_method_added_in_box_are_available_on_eval
    setup_box

    @box.require_relative('box/string_ext')
    @box.require_relative('box/string_ext_eval_caller')

    assert_equal "yay", @box::Baz.yay
  end

  def test_method_added_in_box_are_available_on_eval_with_binding
    setup_box

    @box.require_relative('box/string_ext')
    @box.require_relative('box/string_ext_eval_caller')

    assert_equal "yay, yay!", @box::Baz.yay_with_binding
  end

  def test_methods_and_constants_added_by_include
    setup_box

    @box.require_relative('box/open_class_with_include')

    assert_equal "I'm saying foo 1", @box::OpenClassWithInclude.say
    assert_equal "I'm saying foo 1", @box::OpenClassWithInclude.say_foo
    assert_equal "I'm saying foo 1", @box::OpenClassWithInclude.say_with_obj("wow")

    assert_raise(NameError) { String::FOO }

    assert_equal "foo 1", @box::OpenClassWithInclude.refer_foo
  end

  def test_descendants_follow_ancestors_of_the_current_box
    setup_box

    @box.require_relative('box/descendants')

    assert_include @box::Descendants.ext_descendants, String
    assert_include @box::Descendants.string_descendants, @box::BoxedString

    # a builtin class has its own classext per box, so the include is invisible here
    assert_not_include String.ancestors, @box::DescendantsExt
    assert_not_include @box::DescendantsExt.descendants, String

    # a class defined outside the box shares its classext, so the include is visible here
    assert_include TestBoxDescendantsMain.ancestors, @box::DescendantsExt
    assert_include @box::DescendantsExt.descendants, TestBoxDescendantsMain

    assert_include @box::BoxedString.ancestors, String
    assert_include String.descendants, @box::BoxedString
  end

  def test_prepend_to_builtin_module_in_box
    # Use --disable-gems to keep Kernel untouched in the new box, so that
    # the prepend below is the first copy-on-write of Kernel's classext
    assert_separately([ENV_ENABLE_BOX, '--disable-gems'], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      box.eval('module BoxDecor; def itself; :decorated; end; end; Kernel.prepend(BoxDecor)')
      ancestors = box.eval('Object.ancestors')
      assert_operator ancestors.index(box::BoxDecor), :<, ancestors.index(Kernel)
      assert_equal :decorated, box.eval('Object.new.itself')
      assert_not_include Object.ancestors, box::BoxDecor
      assert_equal 42, 42.itself
    end;
  end

  def test_marshal_round_trip_in_main_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      class BoxMarshalFoo
        attr_reader :value
        def initialize(value)
          @value = value
        end
      end
      obj = Marshal.load(Marshal.dump(BoxMarshalFoo.new(42))) # [Bug #22090]
      assert_instance_of BoxMarshalFoo, obj
      assert_equal 42, obj.value
      assert_instance_of BoxMarshalFoo, Marshal.load(Marshal.dump(BoxMarshalFoo.new(1)), freeze: true)
    end;
  end

  def test_marshal_resolves_classes_in_the_caller_user_box
    setup_box

    obj = @box.eval("class BoxMarshalBar; end; Marshal.load(Marshal.dump(BoxMarshalBar.new))")
    assert_equal "BoxMarshalBar", obj.class.name

    # a class defined only in the box is invisible from the main box
    dump = @box.eval("Marshal.dump(BoxMarshalBar.new)")
    assert_raise_with_message(ArgumentError, /undefined class\/module BoxMarshalBar/) do
      Marshal.load(dump)
    end
  end

  def test_marshal_skips_root_box_frames_in_the_caller_stack
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      class BoxMarshalBaz; end
      # the proc runs in the root box, where BoxMarshalBaz is invisible
      loader = Ruby::Box.root.eval("->(dump) { Marshal.load(dump) }")
      assert_instance_of BoxMarshalBaz, loader.call(Marshal.dump(BoxMarshalBaz.new))
    end;
  end

  def test_require_in_ractor_loads_into_the_box_of_the_caller
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |dir|
        %w[in_box from_outside in_both in_main].each do |name|
          File.write(File.join(dir, "ractor_#{name}.rb"), "module RactorRequire_#{name}; end")
        end
        feature = ->(name) { File.join(dir, "ractor_#{name}.rb").freeze }

        # Kernel#require in a Ractor made in a box
        box = Ruby::Box.new
        box.eval("F = #{feature.("in_box").dump}.freeze")
        assert_equal true, box.eval("Ractor.new { require F }.value")
        assert_equal "constant", box.eval("defined?(RactorRequire_in_box)")
        assert_nil defined?(RactorRequire_in_box)

        # Ruby::Box#require in a Ractor of the main box
        box = Ruby::Box.new
        assert_equal true, Ractor.new(box, feature.("from_outside")) { |b, f| b.require(f) }.value
        assert_equal "constant", box.eval("defined?(RactorRequire_from_outside)")
        assert_nil defined?(RactorRequire_from_outside)

        # a feature the main box has loaded is still loaded into the box
        require feature.("in_both")
        box = Ruby::Box.new
        assert_equal true, Ractor.new(box, feature.("in_both")) { |b, f| b.require(f) }.value
        assert_equal "constant", box.eval("defined?(RactorRequire_in_both)")

        # the main box is unchanged
        assert_equal true, Ractor.new(feature.("in_main")) { |f| require f }.value
        assert_equal "constant", defined?(RactorRequire_in_main)
        assert_equal false, Ractor.new(feature.("in_main")) { |f| require f }.value
      end
    end;
  end

  def test_ractor_argument_copy_in_main_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "date"
      d = Date.parse("Aug 23:55")
      assert_equal d, Ractor.new(d) {|x| x }.value
    end;
  end

  def test_require_in_ractor_in_main_box
    # --enable=gems because the require reaches RubyGems' require without the delegation,
    # and assert_separately runs with --disable=gems.
    assert_in_out_err([ENV_ENABLE_BOX, "--enable=gems", "-W:no-experimental"], "#{<<~"begin;"}\n#{<<~'end;'}", [":ok"], [])
    begin;
      p Ractor.new { require "json"; :ok }.value
    end;
  end
end

class TestBoxDescendantsMain
end

module ProcLookupTestA
  module B
    VALUE = 111
  end
end

class TestBox < Test::Unit::TestCase
  def make_proc_from_block(&b)
    b
  end

  def test_proc_from_main_works_with_global_definitions
    setup_box

    @box.require_relative('box/procs')

    proc_and_labels = [
      [Proc.new { String.new.yay }, "Proc.new"],
      [proc { String.new.yay }, "proc{}"],
      [lambda { String.new.yay }, "lambda{}"],
      [->(){ String.new.yay }, "->(){}"],
      [make_proc_from_block { String.new.yay }, "make_proc_from_block"],
      [@box::ProcInBox.make_proc_from_block { String.new.yay }, "make_proc_from_block in @box"],
    ]

    proc_and_labels.each do |str_pr|
      pr, pr_label = str_pr
      assert_raise(NoMethodError, "NoMethodError expected: #{pr_label}, called in main") { pr.call }
      assert_raise(NoMethodError, "NoMethodError expected: #{pr_label}, called in @box") { @box::ProcInBox.call_proc(pr) }
    end

    const_and_labels = [
      [Proc.new { ProcLookupTestA::B::VALUE }, "Proc.new"],
      [proc { ProcLookupTestA::B::VALUE }, "proc{}"],
      [lambda { ProcLookupTestA::B::VALUE }, "lambda{}"],
      [->(){ ProcLookupTestA::B::VALUE }, "->(){}"],
      [make_proc_from_block { ProcLookupTestA::B::VALUE }, "make_proc_from_block"],
      [@box::ProcInBox.make_proc_from_block { ProcLookupTestA::B::VALUE }, "make_proc_from_block in @box"],
    ]

    const_and_labels.each do |const_pr|
      pr, pr_label = const_pr
      assert_equal 111, pr.call, "111 expected, #{pr_label} called in main"
      assert_equal 111, @box::ProcInBox.call_proc(pr), "111 expected, #{pr_label} called in @box"
    end
  end

  def test_proc_from_box_works_with_definitions_in_box
    setup_box

    @box.require_relative('box/procs')

    proc_types = [:proc_new, :proc_f, :lambda_f, :lambda_l, :block]

    proc_types.each do |proc_type|
      assert_equal 222, @box::ProcInBox.make_const_proc(proc_type).call, "ProcLookupTestA::B::VALUE should be 222 in @box"
      assert_equal "foo", @box::ProcInBox.make_str_const_proc(proc_type).call, "String::FOO should be \"foo\" in @box"
      assert_equal "yay", @box::ProcInBox.make_str_proc(proc_type).call, "String#yay should be callable in @box"
      #
      # TODO: method calls not-in-methods nor procs can't handle the current box correctly.
      #
      # assert_equal "yay,foo,222",
      #              @box::ProcInBox.const_get(('CONST_' + proc_type.to_s.upcase).to_sym).call,
      #              "Proc assigned to constants should refer constants correctly in @box"
    end
  end

  def test_class_module_singleton_methods
    setup_box

    @box.require_relative('box/singleton_methods')

    assert_equal "Good evening!", @box::SingletonMethods.string_greeing # def self.greeting
    assert_equal 42, @box::SingletonMethods.integer_answer # class << self; def answer
    assert_equal([], @box::SingletonMethods.array_blank) # def self.blank w/ instance methods
    assert_equal({status: 200, body: 'OK'}, @box::SingletonMethods.hash_http_200) # class << self; def ... w/ instance methods

    assert_equal([4, 4], @box::SingletonMethods.array_instance_methods_return_size([1, 2, 3, 4]))
    assert_equal([3, 3], @box::SingletonMethods.hash_instance_methods_return_size({a: 2, b: 4, c: 8}))

    assert_raise(NoMethodError) { String.greeting }
    assert_raise(NoMethodError) { Integer.answer }
    assert_raise(NoMethodError) { Array.blank }
    assert_raise(NoMethodError) { Hash.http_200 }
  end

  def test_add_constants_in_box
    setup_box

    # A new box copies the master box's $LOAD_PATH, so the tool/lib entry that
    # tool/test/init.rb adds to the main box at boot is not visible here.
    @box.require(File.expand_path("../../tool/lib/envutil", __dir__))

    String.const_set(:STR_CONST0, 999)
    assert_equal 999, String::STR_CONST0
    assert_equal 999, String.const_get(:STR_CONST0)

    assert_raise(NameError) { String.const_get(:STR_CONST1) }
    assert_raise(NameError) { String::STR_CONST2 }
    assert_raise(NameError) { String::STR_CONST3 }
    assert_raise(NameError) { Integer.const_get(:INT_CONST1) }

    EnvUtil.verbose_warning do
      @box.require_relative('box/consts')
    end

    assert_equal 999, String::STR_CONST0
    assert_raise(NameError) { String::STR_CONST1 }
    assert_raise(NameError) { String::STR_CONST2 }
    assert_raise(NameError) { Integer::INT_CONST1 }

    assert_not_nil @box::ForConsts.refer_all

    assert_equal 112, @box::ForConsts.refer1
    assert_equal 112, @box::ForConsts.get1
    assert_equal 112, @box::ForConsts::CONST1
    assert_equal 222, @box::ForConsts.refer2
    assert_equal 222, @box::ForConsts.get2
    assert_equal 222, @box::ForConsts::CONST2
    assert_equal 333, @box::ForConsts.refer3
    assert_equal 333, @box::ForConsts.get3
    assert_equal 333, @box::ForConsts::CONST3

    @box::EnvUtil.suppress_warning do
      @box::ForConsts.const_set(:CONST3, 334)
    end
    assert_equal 334, @box::ForConsts::CONST3
    assert_equal 334, @box::ForConsts.refer3
    assert_equal 334, @box::ForConsts.get3

    assert_equal 10, @box::ForConsts.refer_top_const

    # use Proxy object to use usual methods instead of singleton methods
    proxy = @box::ForConsts::Proxy.new

    assert_raise(NameError){ proxy.call_str_refer0 }
    assert_raise(NameError){ proxy.call_str_get0 }

    proxy.call_str_set0(30)
    assert_equal 30, proxy.call_str_refer0
    assert_equal 30, proxy.call_str_get0
    assert_equal 999, String::STR_CONST0

    proxy.call_str_remove0
    assert_raise(NameError){ proxy.call_str_refer0 }
    assert_raise(NameError){ proxy.call_str_get0 }

    assert_equal 112, proxy.call_str_refer1
    assert_equal 112, proxy.call_str_get1
    assert_equal 223, proxy.call_str_refer2
    assert_equal 223, proxy.call_str_get2
    assert_equal 333, proxy.call_str_refer3
    assert_equal 333, proxy.call_str_get3

    EnvUtil.suppress_warning do
      proxy.call_str_set3
    end
    assert_equal 334, proxy.call_str_refer3
    assert_equal 334, proxy.call_str_get3

    assert_equal 1, proxy.refer_int_const1

    assert_equal 999, String::STR_CONST0
    assert_raise(NameError) { String::STR_CONST1 }
    assert_raise(NameError) { String::STR_CONST2 }
    assert_raise(NameError) { String::STR_CONST3 }
    assert_raise(NameError) { Integer::INT_CONST1 }
  ensure
    String.__send__(:remove_const, :STR_CONST0) if String.const_defined?(:STR_CONST0, false)
  end

  def test_global_variables
    default_l = $-0
    default_f = $,

    setup_box

    assert_equal "\n", $-0 # equal to $/, line splitter
    assert_equal nil, $,   # field splitter

    @box.require_relative('box/global_vars')

    # read first
    assert_equal "\n", @box::LineSplitter.read
    @box::LineSplitter.write("\r\n")
    assert_equal "\r\n", @box::LineSplitter.read
    assert_equal "\n", $-0

    # write first
    @box::FieldSplitter.write(",")
    assert_equal ",", @box::FieldSplitter.read
    assert_equal nil, $,

    # used only in box
    assert_not_include global_variables, :$used_only_in_box
    @box::UniqueGvar.write(123)
    assert_equal 123, @box::UniqueGvar.read
    assert_nil $used_only_in_box

    # Kernel#global_variables returns the sum of all gvars.
    global_gvars = global_variables.sort
    assert_equal global_gvars, @box::UniqueGvar.gvars_in_box.sort
    @box::UniqueGvar.write_only(456)
    assert_equal (global_gvars + [:$write_only_var_in_box]).sort, @box::UniqueGvar.gvars_in_box.sort
    assert_equal (global_gvars + [:$write_only_var_in_box]).sort, global_variables.sort
  ensure
    EnvUtil.suppress_warning do
      $-0 = default_l
      $, = default_f
    end
  end

  def test_defined_for_global_variables
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      $assigned_in_box = 1
      assert_equal "global-variable", defined?($assigned_in_box)

      assert_nil $never_assigned_in_box
      assert_nil defined?($never_assigned_in_box)

      assert_equal "global-variable", defined?($stdout)

      in_box = Ruby::Box.new.eval(<<~'CODE')
        $assigned_in_inner_box = 1
        [
          defined?($assigned_in_inner_box),
          $never_assigned_in_inner_box,
          defined?($never_assigned_in_inner_box),
          defined?($stdout),
        ]
      CODE
      assert_equal ["global-variable", nil, nil, "global-variable"], in_box
      assert_nil defined?($assigned_in_inner_box)
    end;
  end

  def test_global_variable_alias_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      $aliased_original = 1
      alias $aliased_alias $aliased_original
      assert_equal [1, 1], [$aliased_original, $aliased_alias]
      $aliased_alias = 2
      assert_equal [2, 2], [$aliased_original, $aliased_alias]
      assert_equal "global-variable", defined?($aliased_alias)

      in_box = Ruby::Box.new.eval(<<~'CODE')
        $aliased_original = 3
        seen_through_alias = $aliased_alias
        $aliased_alias = 4
        alias $aliased_in_box $aliased_original
        $aliased_in_box = 5
        [seen_through_alias, $aliased_original, $aliased_in_box]
      CODE
      assert_equal [3, 5, 5], in_box
      assert_equal [2, 2], [$aliased_original, $aliased_alias]
    end;
  end

  def test_trace_var_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      traced = []
      trace_var(:$traced_in_box) {|v| traced << v}
      $traced_in_box = 1
      assert_equal [1], traced
      Ruby::Box.new.eval("$traced_in_box = 2")
      assert_equal [1, 2], traced

      trace_var(:$raise_in_trace) { raise "traced" }
      assert_raise_with_message(RuntimeError, "traced") { $raise_in_trace = 1 }
    end;
  end

  def test_frozen_loaded_features_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      assert_raise_with_message(RuntimeError, /\$LOADED_FEATURES is frozen; cannot append feature/) do
        box.eval('$LOADED_FEATURES.freeze; require "erb"')
      end
    end;
  end

  def test_match_variables_are_not_cached_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      /(?<a>foo)/ =~ 'bar'
      /(?<b>baz)/ =~ 'baz'
      assert_equal "baz", b
      assert_equal "baz", $~.to_s

      /foo/ =~ 'bar'
      assert_nil $~
      /(?<word>foo)(bar)?/ =~ 'foo'
      assert_equal "foo", word
      assert_equal "foo", $~.to_s
      assert_equal "foo", $&
      assert_equal "", $`
      assert_equal "", $'
      assert_equal "foo", $+
    end;
  end

  def test_lastline_not_cached_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      r, w = IO.pipe
      w.write("first\nsecond\n")
      w.close
      STDIN.reopen(r)
      via_gets = Ruby::Box.new.eval(<<~'CODE')
        gets
        _ = $_
        gets
        $_
      CODE
      assert_equal "second\n", via_gets
    end;
  end

  def test_lastline_not_cached_in_nested_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      r, w = IO.pipe
      w.write("outer1\ninner1\ninner2\nouter2\n")
      w.close
      STDIN.reopen(r)
      inner_via_gets, outer_via_gets = Ruby::Box.new.eval(<<~'CODE')
        gets
        _ = $_

        inner_result = Ruby::Box.new.eval(<<~'INNER')
          gets
          _ = $_
          gets
          $_
        INNER

        gets
        [inner_result, $_]
      CODE
      assert_equal "inner2\n", inner_via_gets
      assert_equal "outer2\n", outer_via_gets
    end;
  end

  def test_errinfo_not_cached_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      first, second = Ruby::Box.new.eval(<<~'CODE')
        a = begin; raise "first"; rescue RuntimeError; $!.message; end
        b = begin; raise "second"; rescue RuntimeError; $!.message; end
        [a, b]
      CODE
      assert_equal "first", first
      assert_equal "second", second
    end;
  end

  def test_errinfo_not_cached_in_nested_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      inner_msg, outer_msg = Ruby::Box.new.eval(<<~'CODE')
        outer_a = begin; raise "outer1"; rescue RuntimeError; $!.message; end

        inner_msg = Ruby::Box.new.eval(<<~'INNER')
          begin; raise "inner1"; rescue RuntimeError; $!; end
          begin; raise "inner2"; rescue RuntimeError; $!.message; end
        INNER

        outer_b = begin; raise "outer2"; rescue RuntimeError; $!.message; end
        [inner_msg, outer_b]
      CODE
      assert_equal "inner2", inner_msg
      assert_equal "outer2", outer_msg
    end;
  end

  def test_backtrace_not_cached_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      a_actual, b_actual = Ruby::Box.new.eval(<<~'CODE')
        a_actual = begin; raise "first"; rescue RuntimeError; $@.first[/:(\d+):/, 1].to_i; end
        b_actual = begin; raise "second"; rescue RuntimeError; $@.first[/:(\d+):/, 1].to_i; end
        [a_actual, b_actual]
      CODE
      assert_equal 1, a_actual
      assert_equal 2, b_actual
    end;
  end

  def test_backtrace_not_cached_in_nested_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      inner_actual, outer_actual = Ruby::Box.new.eval(<<~'CODE')
        begin; raise "outer1"; rescue RuntimeError; $@; end
        inner_actual = Ruby::Box.new.eval(<<~'INNER')
          begin; raise "inner1"; rescue RuntimeError; $@; end
          begin; raise "inner2"; rescue RuntimeError; $@.first[/:(\d+):/, 1].to_i; end
        INNER
        outer_actual = begin; raise "outer2"; rescue RuntimeError; $@.first[/:(\d+):/, 1].to_i; end
        [inner_actual, outer_actual]
      CODE
      assert_equal 2, inner_actual
      assert_equal 6, outer_actual
    end;
  end

  def test_stdio_gvar_reassignment_seen_by_kernel_methods
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "stringio"
      orig_stdout, orig_stderr = $stdout, $stderr
      $stdout, $stderr = StringIO.new, StringIO.new
      puts "standard out"
      warn "standard err"
      out, err = $stdout.string, $stderr.string
      $stdout, $stderr = orig_stdout, orig_stderr
      assert_equal "standard out\n", out
      assert_equal "standard err\n", err
    end;
  end

  def test_stdio_gvar_reassignment_in_box_seen_by_kernel_methods
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      out, err = Ruby::Box.new.eval(<<~'CODE')
        require "stringio"
        orig_stdout, orig_stderr = $stdout, $stderr
        $stdout, $stderr = StringIO.new, StringIO.new
        puts "standard out"
        warn "standard err"
        result = [$stdout.string, $stderr.string]
        $stdout, $stderr = orig_stdout, orig_stderr
        result
      CODE
      assert_equal "standard out\n", out
      assert_equal "standard err\n", err
    end;
  end

  def test_child_status_gvar_not_cached_in_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      system(EnvUtil.rubybin, "-e", "exit 3")
      assert_equal 3, $?.exitstatus
      assert_equal Process.last_status.pid, $?.pid
      IO.popen([EnvUtil.rubybin, "-e", "exit 5"]) {|io| io.read}
      assert_equal 5, $?.exitstatus
    end;
  end

  def test_child_status_gvar_not_cached_in_user_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      ruby = EnvUtil.rubybin.dump
      first, second = Ruby::Box.new.eval(<<~CODE)
        system(#{ruby}, "-e", "exit 3")
        first = $?.exitstatus
        system(#{ruby}, "-e", "exit 5")
        [first, $?.exitstatus]
      CODE
      assert_equal 3, first
      assert_equal 5, second
    end;
  end

  def test_pid_gvar_not_cached_in_forked_child
    omit "fork is not supported" unless Process.respond_to?(:fork)
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      _parent_pid = $$
      r, w = IO.pipe
      pid = fork { r.close; w.puts($$ == Process.pid); exit!(true) }
      w.close
      Process.wait(pid)
      assert_equal "true", r.read.chomp
    end;
  end

  def test_errinfo_isolated_between_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box_a = Ruby::Box.new
      box_b = Ruby::Box.new

      a = box_a.eval('begin; raise "a"; rescue; $!.message; end')
      b = box_b.eval('begin; raise "b"; rescue; $!.message; end')

      assert_equal "a", a
      assert_equal "b", b
    end;
  end

  def test_backtrace_isolated_between_boxes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box_a = Ruby::Box.new
      box_b = Ruby::Box.new

      a_line = box_a.eval("\nbegin; raise; rescue; $@.first[/:(\\d+):/, 1].to_i; end")
      b_line = box_b.eval('begin; raise; rescue; $@.first[/:(\d+):/, 1].to_i; end')

      assert_equal 2, a_line
      assert_equal 1, b_line
    end;
  end

  def test_inner_box_rescue_does_not_disturb_outer_box_errinfo
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box_a = Ruby::Box.new
      errinfo_in_inner_rescue, errinfo_after_inner_rescue, errinfo_back_in_outer_rescue = box_a.eval(<<~'A')
        errinfo_in_inner_rescue = errinfo_after_inner_rescue = errinfo_back_in_outer_rescue = nil
        begin
          raise "outer"
        rescue
          errinfo_in_inner_rescue, errinfo_after_inner_rescue = Ruby::Box.new.eval(<<~'B')
            in_rescue = after_rescue = nil
            begin
              raise "inner"
            rescue
              in_rescue = $! && $!.message
            end
            after_rescue = $! && $!.message
            [in_rescue, after_rescue]
          B
          errinfo_back_in_outer_rescue = $! && $!.message
        end
        [errinfo_in_inner_rescue, errinfo_after_inner_rescue, errinfo_back_in_outer_rescue]
      A

      assert_equal "inner", errinfo_in_inner_rescue
      assert_equal "outer", errinfo_after_inner_rescue
      assert_equal "outer", errinfo_back_in_outer_rescue
    end;
  end

  def test_load_path_and_loaded_features
    setup_box

    assert_respond_to $LOAD_PATH, :resolve_feature_path

    @box.require_relative('box/load_path')

    assert_not_equal $LOAD_PATH, @box::LoadPathCheck::FIRST_LOAD_PATH

    assert @box::LoadPathCheck::FIRST_LOAD_PATH_RESPOND_TO_RESOLVE

    box_dir = File.join(__dir__, 'box')
    # TODO: $LOADED_FEATURES in method calls should refer the current box in addition to the loading box.
    # assert_include @box::LoadPathCheck.current_loaded_features, File.join(box_dir, 'blank1.rb')
    # assert_not_include @box::LoadPathCheck.current_loaded_features, File.join(box_dir, 'blank2.rb')
    # assert_predicate @box::LoadPathCheck, :require_blank2
    # assert_include(@box::LoadPathCheck.current_loaded_features, File.join(box_dir, 'blank2.rb'))

    assert_not_include $LOADED_FEATURES, File.join(box_dir, 'blank1.rb')
    assert_not_include $LOADED_FEATURES, File.join(box_dir, 'blank2.rb')
  end

  def test_eval_basic
    setup_box

    # Test basic evaluation
    result = @box.eval("1 + 1")
    assert_equal 2, result

    # Test string evaluation
    result = @box.eval("'hello ' + 'world'")
    assert_equal "hello world", result
  end

  def test_eval_with_constants
    setup_box

    # Define a constant in the box via eval
    @box.eval("TEST_CONST = 42")
    assert_equal 42, @box::TEST_CONST

    # Constant should not be visible in main box
    assert_raise(NameError) { TEST_CONST }
  end

  def test_eval_with_classes
    setup_box

    # Define a class in the box via eval
    @box.eval("class BoxEvalTestClass; def hello; 'from box'; end; end")

    # Class should be accessible in the box
    instance = @box::BoxEvalTestClass.new
    assert_equal "from box", instance.hello

    # Class should not be visible in main box
    assert_raise(NameError) { BoxEvalTestClass }
  end

  def test_eval_isolation
    setup_box

    # Create another box
    n2 = Ruby::Box.new

    # Define different constants in each box
    @box.eval("ISOLATION_TEST = 'first'")
    n2.eval("ISOLATION_TEST = 'second'")

    # Each box should have its own constant
    assert_equal "first", @box::ISOLATION_TEST
    assert_equal "second", n2::ISOLATION_TEST

    # Constants should not interfere with each other
    assert_not_equal @box::ISOLATION_TEST, n2::ISOLATION_TEST
  end

  def test_eval_with_variables
    setup_box

    # Test local variable access (should work within the eval context)
    result = @box.eval("x = 10; y = 20; x + y")
    assert_equal 30, result
  end

  def test_eval_error_handling
    setup_box

    # Test syntax error
    assert_raise(SyntaxError) { @box.eval("1 +") }

    # Test name error
    assert_raise(NameError) { @box.eval("undefined_variable") }

    # Test that box is properly restored after error
    begin
      @box.eval("raise RuntimeError, 'test error'")
    rescue RuntimeError
      # Should be able to continue using the box
      result = @box.eval("2 + 2")
      assert_equal 4, result
    end
  end

  # Tests which run always (w/o RUBY_BOX=1 globally)

  def test_prelude_gems_and_loaded_features
    assert_in_out_err([ENV_ENABLE_BOX, "--enable=gems", "-W:experimental"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
      begin;
        puts ["before:", $LOADED_FEATURES.select{ it.end_with?("/bundled_gems.rb") }&.first].join
        puts ["before:", $LOADED_FEATURES.select{ it.end_with?("/error_highlight.rb") }&.first].join

        require "error_highlight"

        puts ["after:", $LOADED_FEATURES.select{ it.end_with?("/bundled_gems.rb") }&.first].join
        puts ["after:", $LOADED_FEATURES.select{ it.end_with?("/error_highlight.rb") }&.first].join
      end;

      # No additional warnings except for experimental warnings
      assert_equal 2, error.size
      assert_match EXPERIMENTAL_WARNING_LINE_PATTERNS[0], error[0]
      assert_match EXPERIMENTAL_WARNING_LINE_PATTERNS[1], error[1]

      assert_include output.grep(/^before:/).join("\n"), '/bundled_gems.rb'
      refute_includes output.grep(/^before:/).join("\n"), '/error_highlight.rb'
      assert_include output.grep(/^after:/).join("\n"), '/bundled_gems.rb'
      assert_include output.grep(/^after:/).join("\n"), '/error_highlight.rb'
    end
  end

  def test_prelude_gems_and_loaded_features_with_disable_gems
    assert_in_out_err([ENV_ENABLE_BOX, "--disable=gems", "-W:experimental"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
      begin;
        puts ["before:", $LOADED_FEATURES.select{ it.end_with?("/bundled_gems.rb") }&.first].join
        puts ["before:", $LOADED_FEATURES.select{ it.end_with?("/error_highlight.rb") }&.first].join

        require "error_highlight"

        puts ["after:", $LOADED_FEATURES.select{ it.end_with?("/bundled_gems.rb") }&.first].join
        puts ["after:", $LOADED_FEATURES.select{ it.end_with?("/error_highlight.rb") }&.first].join
      end;

      assert_equal 2, error.size
      assert_match EXPERIMENTAL_WARNING_LINE_PATTERNS[0], error[0]
      assert_match EXPERIMENTAL_WARNING_LINE_PATTERNS[1], error[1]

      refute_includes output.grep(/^before:/).join("\n"), '/bundled_gems.rb'
      refute_includes output.grep(/^before:/).join("\n"), '/error_highlight.rb'
      refute_includes output.grep(/^after:/).join("\n"), '/bundled_gems.rb'
      assert_include output.grep(/^after:/).join("\n"), '/error_highlight.rb'
    end
  end

  def test_calling_root_box_methods_does_not_change_user_boxes_newly_created
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "here = '#{__dir__}'; #{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true, timeout: 60)
    begin;
      assert_not_include Object.constants.sort, :Find # required by Pathname#find
      assert_not_include Ruby::Box.root.eval("Object.constants.sort"), :Find
      b1 = Ruby::Box.new
      assert_not_include b1.eval("Object.constants.sort"), :Find

      require 'pathname'
      Pathname.new(here).find{|path| path.directory?}
      assert_include Object.constants.sort, :Find # required by Pathname#find

      assert_not_include Ruby::Box.root.eval("Object.constants.sort"), :Find
      assert_not_include b1.eval("Object.constants.sort"), :Find

      Ruby::Box.root.eval("require 'pathname'; Pathname.new('#{here}').find{|path| path.directory? }")
      assert_include Ruby::Box.root.eval("Object.constants.sort"), :Find

      assert_not_include b1.eval("Object.constants.sort"), :Find
      b2 = Ruby::Box.new
      assert_not_include b2.eval("Object.constants.sort"), :Find
    end;
  end

  def test_boxes_have_different_rubygems
    # assert_separately w/ ENV_ENABLE_BOX and --enable=gems causes timeouts on CI @ Windows
    assert_in_out_err([ENV_ENABLE_BOX, "--enable=gems"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
      begin;
        require "json"
        h = {main: Gem.object_id, root: Ruby::Box.root.eval("Gem").object_id, box: Ruby::Box.new.eval("Gem").object_id}
        puts h.to_json
      end;
      require "json"
      result = JSON.parse(output.first, symbolize_names: true)
      assert_not_equal result[:main], result[:root]
      assert_not_equal result[:box], result[:root]
      assert_not_equal result[:main], result[:box]
    end
  end

  def test_free_at_exit_in_a_box
    assert_ruby_status([ENV_ENABLE_BOX.merge("RUBY_FREE_AT_EXIT" => "1"), "-e;"], timeout: 30)
  end

  def test_bundler_setup_not_loaded_while_decorator_gems_are_autoloaded
    with_bundler_setup_log do |env|
      # assert_separately w/ ENV_ENABLE_BOX and --enable=gems causes timeouts on CI @ Windows
      assert_in_out_err([env, "--enable=gems"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
        begin;
          Ruby::Box.new
          autoloaded = %i[ErrorHighlight DidYouMean SyntaxSuggest].any? {|c| Object.autoload?(c) }
          loaded = File.readlines(ENV["BUNDLER_SETUP_LOG"], chomp: true)
          puts loaded == (autoloaded ? [] : ["true"]) ? "ok" : "loaded in #{loaded.inspect}"
        end;
        assert_equal ["ok"], output
      end
    end
  end

  def test_bundler_setup_loaded_only_in_main_box
    with_bundler_setup_log do |env|
      opts = [env, "--enable=gems", "--disable=error_highlight", "--disable=did_you_mean", "--disable=syntax_suggest"]
      assert_in_out_err(opts, "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
        begin;
          Ruby::Box.new
          puts File.readlines(ENV["BUNDLER_SETUP_LOG"], chomp: true)
        end;
        assert_equal ["true"], output
      end
    end
  end

  # Runs a BUNDLER_SETUP script that records the box it was loaded in, after
  # touching RubyGems through TOPLEVEL_BINDING as Bundler does for gemspecs.
  def with_bundler_setup_log
    Tempfile.create(["bundler_setup", ".rb"]) do |setup|
      Tempfile.create(["bundler_setup_log", ".txt"]) do |log|
        setup.puts 'eval("Gem::Specification", TOPLEVEL_BINDING.dup)'
        setup.puts 'File.write(ENV["BUNDLER_SETUP_LOG"], "#{Ruby::Box.current.main?}\n", mode: "a")'
        setup.close
        log.close

        yield ENV_ENABLE_BOX.merge("BUNDLER_SETUP" => setup.path, "BUNDLER_SETUP_LOG" => log.path)
      end
    end
  end

  def test_top_level_definition_methods_in_a_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      path = File.join(ENV["TEST_DIR"], "box", "top_level_methods.rb")

      assert Ruby::Box.new.load(path)
      assert load(path, true)
    end;
  end

  def test_top_self_of_a_file_loaded_into_a_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      TOP_SELVES = []
      path = File.join(ENV["TEST_DIR"], "box", "top_self.rb")
      box1 = Ruby::Box.new
      box2 = Ruby::Box.new

      box1.require(path)
      box1.load(path)
      box2.load(path)
      load(path, true)
      required, loaded, other_box, wrapped = TOP_SELVES

      assert_same required, loaded
      assert_not_same self, loaded
      assert_not_same loaded, other_box
      assert_not_same self, wrapped
      assert_not_same loaded, wrapped
      TOP_SELVES.each do |main|
        assert_empty %i[define_method include private public ruby2_keywords using] -
                     main.singleton_class.private_instance_methods(false)
      end
    end;
  end

  def test_load_defines_top_level_methods_in_object
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      box.load(File.join(ENV["TEST_DIR"], "box", "define_toplevel.rb"))

      assert_equal "foooooooooo", box.eval("Object.new.send(:foo)")
      assert_not_include box.private_instance_methods(false), :foo
    end;
  end

  def test_box_main_does_not_copy_changes_to_main
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      TOP_SELVES = []
      @ivar = 1
      def self.main_only = nil
      extend Comparable

      Ruby::Box.new.load(File.join(ENV["TEST_DIR"], "box", "top_self.rb"))
      main = TOP_SELVES.first

      assert_empty main.instance_variables
      assert_not_respond_to main, :main_only
      assert_not_kind_of Comparable, main
    end;
    assert_ruby_status([ENV_ENABLE_BOX], "freeze; Ruby::Box.new")
  end

  def test_wrapped_load_into_a_box_clones_the_box_main
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      TOP_SELVES = []
      path = File.join(ENV["TEST_DIR"], "box", "top_self.rb")
      @ivar = 1
      box = Ruby::Box.new

      box.load(path)
      box.load(path, true)
      loaded, wrapped = TOP_SELVES

      assert_not_same loaded, wrapped
      assert_empty wrapped.instance_variables
      assert_empty %i[define_method include private public ruby2_keywords using] -
                   wrapped.singleton_class.private_instance_methods(false)
    end;
  end

  def test_require_list_loaded_only_in_main_box
    Tempfile.create(["req_a", ".rb"]) do |t1|
      Tempfile.create(["req_b", ".rb"]) do |t2|
        t1.puts "module FooBarA; end"
        t1.close
        t2.puts "module FooBarB; end"
        t2.close

        opts = [ENV_ENABLE_BOX, "-r#{t1.path}", "-r#{t2.path}"]
        assert_separately(opts, __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
        begin;
          main_constants = Object.constants
          assert_include main_constants, :FooBarA
          assert_include main_constants, :FooBarB

          root_constants = Ruby::Box.root.eval("Object.constants.sort")
          master_constants = Ruby::Box.master.eval("Object.constants.sort")
          assert_not_include root_constants, :FooBarA
          assert_not_include root_constants, :FooBarB
          assert_not_include master_constants, :FooBarA
          assert_not_include master_constants, :FooBarB
        end;
      end
    end
  end

  def test_root_and_main_methods
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      pend unless Ruby::Box.respond_to?(:root) and Ruby::Box.respond_to?(:main) # for RUBY_DEBUG > 0

      assert_respond_to Ruby::Box.root, :root?
      assert_respond_to Ruby::Box.main, :main?

      assert_predicate Ruby::Box.root, :root?
      assert_predicate Ruby::Box.main, :main?
      assert_equal Ruby::Box.main, Ruby::Box.current

      $a = 1
      $LOADED_FEATURES.push("/tmp/foobar")

      assert_equal 2, Ruby::Box.root.eval('$a = 2; $a')
      assert_not_include Ruby::Box.root.eval('$LOADED_FEATURES.push("/tmp/barbaz"); $LOADED_FEATURES'), "/tmp/foobar"
      assert_equal "FooClass", Ruby::Box.root.eval('class FooClass; end; Object.const_get(:FooClass).to_s')

      assert_equal 1, $a
      assert_not_include $LOADED_FEATURES, "/tmp/barbaz"
      assert_not_operator Object, :const_defined?, :FooClass
    end;
  end

  def test_basic_box_detections
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      $gvar1 = 'bar'
      code = <<~EOC
      BOX1 = Ruby::Box.current
      $gvar1 = 'foo'

      def toplevel = $gvar1

      class Foo
        BOX2 = Ruby::Box.current
        BOX2_proc = ->(){ BOX2 }
        BOX3_proc = ->(){ Ruby::Box.current }

        def box4 = Ruby::Box.current
        def self.box5 = BOX2
        def self.box6 = Ruby::Box.current
        def self.box6_proc = ->(){ Ruby::Box.current }
        def self.box7
          res = []
          [1,2].chunk{ it.even? }.each do |bool, members|
            res << Ruby::Box.current.object_id.to_s + ":" + bool.to_s + ":" + members.map(&:to_s).join(",")
          end
          res
        end

        def self.yield_block = yield
        def self.call_block(&b) = b.call

        def self.gvar1 = $gvar1
        def self.call_toplevel = toplevel
      end
      FOO_NAME = Foo.name

      module Kernel
        def foo_box = Ruby::Box.current
        module_function :foo_box
      end

      BOX_X = Foo.new.box4
      BOX_Y = foo_box
      EOC
      box.eval(code)
      outer = Ruby::Box.current
      assert_equal box, box::BOX1 # on TOP frame
      assert_equal box, box::Foo::BOX2 # on CLASS frame
      assert_equal box, box::Foo::BOX2_proc.call # proc -> a const on CLASS
      assert_equal box, box::Foo::BOX3_proc.call # proc -> the current
      assert_equal box, box::Foo.new.box4 # instance method  -> the current
      assert_equal box, box::Foo.box5     # singleton method -> a const on CLASS
      assert_equal box, box::Foo.box6     # singleton method -> the current
      assert_equal box, box::Foo.box6_proc.call # method returns a proc -> the current

      # a block after CFUNC/IFUNC in a method -> the current
      assert_equal ["#{box.object_id}:false:1", "#{box.object_id}:true:2"], box::Foo.box7

      assert_equal outer, box::Foo.yield_block{ Ruby::Box.current } # method yields
      assert_equal outer, box::Foo.call_block{ Ruby::Box.current }  # method calls a block

      assert_equal 'foo', box::Foo.gvar1 # method refers gvar
      assert_equal 'bar', $gvar1        # gvar value out of the box
      assert_equal 'foo', box::Foo.call_toplevel # toplevel method referring gvar

      assert_equal box, box::BOX_X # on TOP frame, referring a class in the current
      assert_equal box, box::BOX_Y # on TOP frame, referring Kernel method defined by a CFUNC method

      assert_equal "Foo", box::FOO_NAME
      assert_equal "Foo", box::Foo.name
    end;
  end

  def test_symbol_to_proc_with_escaped_binding
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      # Regression test for [BUG] Local ep without cme/box, flags: 66660087.
      # binding() may escape TOP env and propagate LOCAL to IFUNC frames.
      assert_nothing_raised do
        using Module.new {
          refine ::Binding do
            def eval_methods
              ::Kernel.instance_method(:methods).bind_call(receiver)
            end
          end
        }

        result = binding.eval_methods.map(&:to_s)
        assert_kind_of Array, result
        assert result.all? { |x| x.is_a?(String) }
      end
    end;
  end

  def test_method_to_proc_called_from_ruby_frame
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      # Regression test for [BUG] Local ep without cme/box, flags: 77770021.
      # An ifunc proc invoked directly from a Ruby frame (e.g. Proc#call)
      # has no enclosing CFUNC frame, so the caller Ruby frame determines
      # the box.
      assert_nothing_raised do
        method(:require).to_proc.call("English")
      end
      assert_equal 1, $LOADED_FEATURES.grep(/English/).size
    end;
  end

  def test_symbol_to_proc_uses_current_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new

      normal, via_sym_proc = box.eval(<<~'RUBY')
        class Array
          def box_only_method
            :ok
          end
        end

        normal = [[1]].flat_map { |ary| ary.box_only_method }
        via_sym_proc = [[1]].flat_map(&:box_only_method)
        [normal, via_sym_proc]
      RUBY

      assert_equal [:ok], normal
      assert_equal [:ok], via_sym_proc

      assert_raise(NoMethodError) { [1].box_only_method }
    end;
  end

  def test_symbol_to_proc_uses_main_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      class Array
        def main_box_only_method
          :ok
        end
      end

      assert_equal [:ok], [[1]].flat_map { |ary| ary.main_box_only_method }
      assert_equal [:ok], [[1]].flat_map(&:main_box_only_method)
    end;
  end

  def test_very_basic_method_calls_and_constants
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      code = <<~EOC
      consts = Object.constants
      [consts.include?(:String), consts.include?(:Array)]
      EOC
      assert_equal([true, true], Ruby::Box.current.eval(code))
      assert_equal([true, true], Ruby::Box.root.eval(code))
    end;
  end

  def test_loading_extension_libs_in_main_box_1
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true, timeout: 60)
    begin;
      require "ruby/prism"
      require "optparse"
      require "date"
      require "time"
      require "delegate"
      require "singleton"
      require "pp"
      require "fileutils"
      require "tempfile"
      require "tmpdir"
      require "json"
      require "psych"
      require "yaml"
      expected = 1
      assert_equal expected, 1
    end;
  end

  def test_loading_extension_libs_in_main_box_2
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true, timeout: 60)
    begin;
      require "zlib"
      require "open3"
      require "ipaddr"
      require "net/http"
      require "openssl"
      require "socket"
      require "uri"
      require "digest"
      require "erb"
      require "stringio"
      require "monitor"
      require "timeout"
      require "securerandom"
      expected = 1
      assert_equal expected, 1
    end;
  end

  def test_mark_box_object_referred_only_from_binding
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      box.eval('class Integer; def +(*)=42; end')
      b = box.eval('binding')
      box = nil # remove direct reference to the box

      assert_equal 42, b.eval('1+2')

      GC.stress = true
      GC.start

      assert_equal 42, b.eval('1+2')
    end;
  end

  def test_loaded_extension_deleted_in_user_box
    require 'tmpdir'
    Dir.mktmpdir do |tmpdir|
      env = ENV_ENABLE_BOX.merge({'TMPDIR'=>tmpdir})
      assert_ruby_status([env], "#{<<~"begin;"}\n#{<<~'end;'}")
      begin;
        require "json"
      end;
      assert_empty(Dir.children(tmpdir))
    end
  end

  def test_loading_extension_from_deep_path_in_user_box
    require 'date'
    dlext = RbConfig::CONFIG['DLEXT']
    src = $LOADED_FEATURES.find {|f| f.end_with?("date_core.#{dlext}")}
    omit "date_core.#{dlext} is not loaded dynamically" unless src && File.exist?(src)

    require 'tmpdir'
    require 'fileutils'
    Dir.mktmpdir do |tmpdir|
      # deep enough that this path flattened into a single file name exceeds NAME_MAX
      deep = File.join(tmpdir, "d" * 90, "e" * 90, "f" * 90)
      FileUtils.mkdir_p(deep)
      FileUtils.cp(src, deep)
      env = ENV_ENABLE_BOX.merge({'BOX_TEST_EXT_FEATURE'=>File.join(deep, "date_core")})
      assert_ruby_status([env], "#{<<~"begin;"}\n#{<<~'end;'}")
      begin;
        require ENV['BOX_TEST_EXT_FEATURE'] or raise "already loaded"
        raise "Date is not defined" unless defined?(Date)
      end;
    end
  end

  def test_extension_loading_survives_fork_in_user_box
    omit "fork is not supported" unless Process.respond_to?(:fork)

    assert_ruby_status([ENV_ENABLE_BOX], "#{<<~"begin;"}\n#{<<~'end;'}")
    begin;
      Ruby::Box.new.require "digest/md5"
      pid = fork {Ruby::Box.new.require "digest/sha2"}
      raise "extension loading failed in the child" unless Process.wait2(pid)[1].success?
      Ruby::Box.new.require "digest/sha2"
    end;
  end

  def test_root_box_iclasses_should_be_boxable
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      Ruby::Box.root.eval("class IMath; include Math; end") # (*)
      module Math
        def foo = :foo
      end
      # This test crashes here if iclasses (created at the line (*) is not boxable)
      class IMath2; include Math; end
      assert_equal :foo, IMath2.new.foo
      assert_raise NoMethodError do
        Ruby::Box.root.eval("IMath.new.foo")
      end
    end;
  end

  def test_user_box_iclass_with_module_modified_in_another_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      # A user box creates a class that includes a core module.
      # The ICLASS is allocated in the user box context (non-boxable).
      box1 = Ruby::Box.new
      box1.eval("class IMath; include Math; end")

      # A second user box adds an instance method on that module,
      # triggering classext duplication which iterates the module's
      # subclass list and encounters box1's non-boxable ICLASS.
      box2 = Ruby::Box.new
      box2.eval("module Math; def box2_test = :box2; end")

      assert_equal :box2, box2.eval("Class.new { include Math }.new.box2_test")
    end;
  end

  def test_method_invalidation_between_boxes_1
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      b = Ruby::Box.new
      b.eval(<<~'RUBY')
      Module.prepend(Module.new)
        class C; end
        class D < C; end
        def C.===(x) = true
      RUBY

      assert String === "x"
      assert b # to prevent GCing b
    end;
  end

  def test_method_invalidation_between_boxes_2
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      PrepM = Module.new
      Module.prepend(PrepM)
      Module.new.include?(Module.new)

      b = Ruby::Box.new
      b.eval(<<~'RUBY')
        Module.class_eval { def _test_method; end }

        class C; end
        class D < C; end
        def C.include?(x) = true
      RUBY

      Module.new.include?(Module.new)
    end;
  end

  def test_method_call_in_isolated_proc_from_class_frame
    # A TOP/CLASS local env stores its box in the SPECVAL slot (VM_ENV_BOX);
    # Ractor.make_shareable's env copy must preserve it, or any method call
    # inside the isolated proc dereferences a NULL box and crashes the VM.
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      module BoxIsolatedProcTest
        PROC = Ractor.make_shareable(->(x){ x.to_s })
      end
      assert_equal "42", BoxIsolatedProcTest::PROC.call(42)
    end;
  end

  def test_reinitialize_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      box = Ruby::Box.new
      box.eval("class String; def _test_reinit_foo = 1; end")
      assert_raise_with_message(TypeError, /already initialized/) { box.send(:initialize) }
      box.eval("class String; def _test_reinit_bar = 2; end")
      GC.start
      assert_equal 1, box.eval('""._test_reinit_foo')
      assert_equal 2, box.eval('""._test_reinit_bar')
    end;
  end

  def test_builtin_module_copied_into_box_survives_gc_stress
    # Not assert_separately, since loading test/unit copies Kernel into the main box first.
    assert_in_out_err([ENV_ENABLE_BOX, "--disable-gems"], "#{<<-"begin;"}\n#{<<-'end;'}") do |output, error|
      begin;
        GC.stress = true
        module Kernel
          def _test_defined_in_main_box; end
        end
        GC.start
        GC.stress = false
        p Kernel.instance_methods(false).include?(:_test_defined_in_main_box)
      end;
      assert_equal ["true"], output
    end
  end

  def test_ruby_prism_changed_in_a_box_stays_in_the_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      boxes = 2.times.map { Ruby::Box.new }
      boxes.each_with_index do |box, i|
        box.eval("class Ruby::Prism::Node; def mark#{i} = 1; end; Ruby::Prism::CurrentVersionError.define_method(:mark#{i}) { 1 }")
      end
      assert_equal [true, false], boxes[0].eval("n = Ruby::Prism.parse('1').value; [n.respond_to?(:mark0), n.respond_to?(:mark1)]")
      assert_equal [false, true], boxes[1].eval("Ruby::Prism::CurrentVersionError.method_defined?(:mark0) ? [true, false] : [false, Ruby::Prism::CurrentVersionError.method_defined?(:mark1)]")
      refute_respond_to Ruby::Prism.parse("1").value, :mark0
      refute Ruby::Prism::CurrentVersionError.method_defined?(:mark0)
    end;
  end

  def test_iseq_runs_in_one_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      MAIN_ONLY = :main
      class Integer; def iseq_box_m = :main; end
      box = Ruby::Box.new
      box.eval("class Integer; def iseq_box_m = :box; end")

      # Run in main first: the box must not read main's constant from the caches.
      const = RubyVM::InstructionSequence.compile("MAIN_ONLY")
      assert_equal :main, const.eval
      box.const_set(:CONST_ISEQ, const)
      assert_raise(RuntimeError) { box.eval("CONST_ISEQ.eval") }
      assert_equal :main, const.eval

      # Run in the box first: main must not call the box's method from the caches.
      meth = RubyVM::InstructionSequence.compile("1.iseq_box_m")
      box.const_set(:METH_ISEQ, meth)
      assert_equal :box, box.eval("METH_ISEQ.eval")
      assert_equal :box, box.eval("METH_ISEQ.eval")
      assert_raise(RuntimeError) { meth.eval }

      # An iseq the load_iseq hook hands to two boxes runs in the first only. The hook
      # is defined in main and in each box, so it is found in whichever box is asked.
      Dir.mktmpdir do |dir|
        file = File.join(dir, "iseq_box_feature.rb")
        File.write(file, "ISEQ_BOX_FEATURE = :loaded")
        SHARED_ISEQ = RubyVM::InstructionSequence.compile_file(file)
        hook = "class << RubyVM::InstructionSequence; def load_iseq(path) = SHARED_ISEQ; end"
        eval(hook)
        boxes = 2.times.map do
          b = Ruby::Box.new
          b.const_set(:SHARED_ISEQ, SHARED_ISEQ)
          b.eval(hook)
          b
        end
        assert_equal true, boxes[0].require(file)
        assert_equal :loaded, boxes[0]::ISEQ_BOX_FEATURE
        assert_raise(RuntimeError) { boxes[1].require(file) }
      end
    end;
  end

  def test_load_iseq_hook_of_the_loading_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      HOOKED = []
      class << RubyVM::InstructionSequence
        def load_iseq(path) = (HOOKED << [:main, File.basename(path)]; nil)
      end
      box = Ruby::Box.new
      box.const_set(:HOOKED, HOOKED)
      box.eval("class << RubyVM::InstructionSequence; def load_iseq(path) = (HOOKED << [:box, File.basename(path)]; nil); end")

      Dir.mktmpdir do |dir|
        file = ->(name) { File.join(dir, name).tap { File.write(_1, "") } }
        box.require(file["box_require.rb"])
        box.load(file["box_load.rb"])
        box.eval("require #{file["eval_require.rb"].dump}")
        require file["main_require.rb"]
      end
      assert_equal [[:box, "box_require.rb"], [:box, "box_load.rb"], [:box, "eval_require.rb"],
                    [:main, "main_require.rb"]], HOOKED
    end;
  end

  def test_ractor_in_box_resolves_constants
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      assert_equal Object, Ruby::Box.new.eval("Ractor.new { Object }.value")
    end;
  end

  def test_only_copies_of_plain_data_cross_a_restricted_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 26)
      data = ["a", { "k" => [1, 2.5, :s, 1..2, 2**70] }]
      box.const_set(:DATA_IN, data)
      box.eval('DATA_IN << "box"; DATA_IN[1]["k"] << 3')
      assert_equal ["a", { "k" => [1, 2.5, :s, 1..2, 2**70] }], data
      assert_equal ["a", { "k" => [1, 2.5, :s, 1..2, 2**70, 3] }, "box"], box.eval("DATA_IN")
      klass = Class.new
      [Object.new, klass, klass.new, proc { 1 }, binding, "s".tap { def _1.x = 1 }, Hash.new(0), [Object.new],
       Class.new(String).new("x")].each do |obj|
        assert_raise(TypeError, obj.inspect) { box.const_set(:REFUSED, obj) }
      end
      assert_raise(TypeError) { box.eval("Object.new") }
      assert_raise(TypeError) { box.eval("Class.new") }
      assert_raise(TypeError) { box.eval("-> { 1 }") }
      result = box.eval("$kept = [+'x']")
      assert_not_same result, box.eval("$kept")
      assert_equal ["x"], result
      box.instance_variable_set(:@note, "main")
      assert_raise(SecurityError) { box.eval("Ruby::Box.current") }
      assert_equal 2, Ruby::Box.new.tap { _1.const_set(:O, Object.new) }.eval("1 + 1")
    end;
  end

  def test_restricted_box_is_sealed
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 26)
      assert_raise(SecurityError) { box.eval("Ruby::Box.main") }
      assert_raise(SecurityError) { box.eval("Ruby::Box.new.eval('Ruby::Box.root')") }
      assert_raise(NameError) { box.eval("Ruby::Box::MAIN") }
      assert_raise(SecurityError) { box.eval("ObjectSpace.each_object(String) {}") }
      assert_raise(SecurityError) { box.eval("at_exit {}") }
      assert_raise(Ractor::RemoteError) { box.eval("Ractor.new { Ruby::Box.main }.value") }
      assert_not_equal Thread.main.object_id, box.eval("Thread.main.object_id")
      box.eval("Thread.main[:k] = 1; Ractor[:k] = 1")
      assert_nil Thread.main[:k]
      assert_nil Ractor[:k]
      SEALED_SECRET = 1
      assert_raise(NameError) { box.eval("TOPLEVEL_BINDING.eval('SEALED_SECRET')") }
      box.eval("TOPLEVEL_BINDING.local_variable_set(:sealed_local, 1)")
      assert_not_include TOPLEVEL_BINDING.local_variables, :sealed_local
      assert_equal true, box.eval("TOPLEVEL_BINDING.receiver.equal?(self)")
      assert_equal "<main>", box.eval("TOPLEVEL_BINDING.eval(%q{caller_locations(0, 1)[0].label})")
      other = Ruby::Box.new(project: Dir.pwd, cpu_seconds: 10, memory_bytes: 1 << 28)
      box.eval("@top_ivar = 1")
      assert_equal [], other.eval("instance_variables")
      assert_not_include instance_variables, :@top_ivar
      assert_equal 1, box.eval("TOPLEVEL_BINDING.eval('define_method(:top_dm) { 1 }; top_dm')")
      assert_raise(SecurityError) { box.eval("Regexp.timeout = 1") }
      srand(7)
      expected = [rand, rand]
      srand(7)
      first = rand
      box.eval("srand(1)")
      assert_equal [1, 2], [box.eval("srand(2)"), box.eval("srand(1)")]
      seq = box.eval("[rand, rand]")
      box.eval("srand(1)")
      other.eval("srand(1); 3.times { rand }")
      assert_equal seq, box.eval("[rand, rand]")
      assert_equal expected, [first, rand]
    end;
  end

  def test_restricted_box_tracepoint_sees_only_its_frames
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      def outside_call = 1
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 26)
      box.eval("def inside_call = 1; $calls = []; $tp = TracePoint.new(:call) { $calls << it.method_id }; $tp.enable")
      outside_call
      box.eval("inside_call")
      assert_equal [:inside_call], box.eval("$tp.disable; $calls")
    end;
  end

  def test_restricted_box_files_stay_in_the_project
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |root|
        project = File.join(root, "project")
        Dir.mkdir(project)
        Dir.mkdir(File.join(project, ".git"))
        File.write(File.join(root, "secret.txt"), "secret")
        File.symlink(File.join(root, "secret.txt"), File.join(project, "link"))
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)

        assert_equal File.realpath(project), box.eval("Dir.pwd")
        assert_equal "x", box.eval("File.write('a.txt', 'x'); File.read('a.txt')")
        assert_equal ["a.txt", "link"], box.eval("Dir.children('.').sort - ['.git']")
        assert_equal ["a.txt"], box.eval("Dir.glob('*.txt')")
        assert_equal 0, box.eval("File.rename('a.txt', 'b.txt'); File.delete('b.txt'); Dir.mkdir('d'); Dir.rmdir('d')")

        assert_raise(Errno::EACCES) { box.eval("File.read('../secret.txt')") }
        assert_raise(Errno::EACCES) { box.eval("File.read(#{File.join(root, "secret.txt").dump})") }
        assert_raise(Errno::EXDEV) { box.eval("File.read('link')") }
        assert_raise(Errno::EXDEV) { box.eval("File.symlink('/etc/hostname', 'l2'); File.read('l2')") }
        assert_raise(Errno::EACCES) { box.eval("File.write('.git/config', 'x')") }
        assert_raise(Errno::EACCES) { box.eval("Dir.children('..')") }
        assert_raise(Errno::EACCES) { box.eval("File.rename('link', '../moved')") }
        assert_raise(SecurityError) { box.eval("Dir.chdir('..')") }
        assert_raise(SecurityError) { box.eval("File.umask(0)") }
        assert_raise(SecurityError) { box.eval("IO.for_fd(1, autoclose: false)") }
        assert_raise(SecurityError) { box.eval("STDOUT.reopen(File::NULL)") }
        assert_raise(SecurityError) { box.eval("syscall(39)") }
        assert_equal "secret", File.read(File.join(root, "secret.txt"))
      end
    end;
  end

  def test_restricted_box_makes_and_removes_parents_in_the_project
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |root|
        project = File.join(root, "project")
        Dir.mkdir(project)
        Dir.mkdir(File.join(project, ".git"))
        File.symlink(root, File.join(project, "out"))
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)

        assert_equal 0, box.eval("Dir.mkdir('a/b/c', parents: true)")
        assert_equal 0, box.eval("Dir.mkdir('a/b/c', parents: true)")
        assert File.directory?(File.join(project, "a/b/c"))
        assert_equal 0, box.eval("Dir.rmdir('a/b/c', parents: true)")
        refute File.exist?(File.join(project, "a"))

        assert_raise(Errno::EACCES) { box.eval("Dir.mkdir('../made/x', parents: true)") }
        assert_raise(Errno::EACCES) { box.eval("Dir.mkdir(#{File.join(root, "made/x").dump}, parents: true)") }
        assert_raise(Errno::EXDEV) { box.eval("Dir.mkdir('out/made/x', parents: true)") }
        assert_raise(Errno::EACCES) { box.eval("Dir.mkdir('.git/hooks/x', parents: true)") }
        refute File.exist?(File.join(root, "made"))
        refute File.exist?(File.join(project, ".git/hooks"))

        Dir.mkdir(File.join(root, "keep"))
        assert_raise(Errno::EACCES) { box.eval("Dir.rmdir(#{File.join(root, "keep").dump}, parents: true)") }
        assert_raise(Errno::EACCES) { box.eval("Dir.rmdir('.git', parents: true)") }
        assert File.directory?(File.join(root, "keep"))
        assert File.directory?(File.join(project, ".git"))
      end
    end;
  end

  def test_restricted_box_processes_network_and_loading
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |root|
        File.write(File.join(root, "lib.rb"), "LIB = 1")
        project = File.join(root, "project")
        Dir.mkdir(project)
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)

        %w[system('true') `true` spawn('true') IO.popen(['true']) fork Process.kill(0,Process.pid) exec('true')
           Process.setrlimit(:NOFILE,64)].each do |code|
          assert_raise(SecurityError, code) { box.eval(code) }
        end
        assert_raise(SecurityError) { box.eval("require 'socket'; TCPSocket.new('127.0.0.1', 1)") }
        assert_raise(SecurityError) { box.eval("require 'socket'; Addrinfo.getaddrinfo('localhost', nil)") }
        assert_operator box.eval("require 'etc'; Etc.nprocessors"), :>=, 1
        assert_kind_of Integer, box.eval("Etc.sysconf(Etc::SC_PAGESIZE)")
        assert_raise(Errno::EACCES) { box.eval("Dir.children(Etc.systmpdir)") }
        %w[Etc.getlogin Etc.getpwuid Etc.getpwnam('root') Etc.passwd Etc::Passwd.each{} Etc.getpwent Etc.setpwent
           Etc.endpwent Etc.getgrgid Etc.getgrnam('root') Etc.group Etc::Group.each{} Etc.getgrent Etc.setgrent
           Etc.endgrent Etc.uname].each do |code|
          assert_raise(SecurityError, code) { box.eval(code) }
        end
        assert_raise(SecurityError) { box.eval("require #{File.join(root, "lib.rb").dump}") }
        assert_raise(SecurityError) { box.eval("$LOAD_PATH.unshift(#{root.dump}); require 'lib'") }
        assert_raise(SecurityError) { box.eval("RubyVM::InstructionSequence.load_from_binary(RubyVM::InstructionSequence.compile('1').to_binary)") }
        assert_equal '{"a":1}', box.eval("require 'json'; JSON.generate(a: 1)")
        assert_equal 2, box.eval("Dir.mkdir('loaded'); File.write('loaded/h.rb', 'H = 2'); require File.join(Dir.pwd, 'loaded/h'); H")
        assert_equal 3, box.eval("Dir.mkdir('lib'); File.write('lib/l.rb', 'L = 3'); require_relative File.join(Dir.pwd, 'lib/l'); L")

        assert_nil box.eval("ENV['HOME']")
        box.eval("ENV['BOX_TEST_ENV'] = 'box'")
        assert_nil ENV['BOX_TEST_ENV']
      end
    end;
  end

  def test_restricted_box_stop_and_budgets
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true, timeout: 60)
    begin;
      require "tmpdir"
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 1, memory_bytes: 1 << 24)

      Thread.new { sleep 0.3; box.stop }
      e = assert_raise(Ruby::Box::Stopped) { box.eval("$ran = []; begin; loop {}; rescue Exception; retry; ensure; $ran << 1; end") }
      assert_equal "the box was stopped", e.message
      assert_equal [], box.eval("$ran")

      e = assert_raise(Ruby::Box::Stopped) { box.eval("begin; loop {}; rescue Exception; retry; end") }
      assert_match(/CPU budget/, e.message)
      assert_raise(Ruby::Box::Stopped) { box.eval("2.times.map { Thread.new { loop {} } }.each(&:join)") }
      assert_raise(Ruby::Box::Stopped) { box.eval("Ruby::Box.new.eval('loop {}')") }

      e = assert_raise(Ruby::Box::Stopped) { box.eval("'x' * (64 << 20)") }
      assert_match(/allocation budget/, e.message)
      assert_raise(Ruby::Box::Stopped) { box.eval("Array.new(1_000_000) { Object.new }") }

      # A Ractor made in the box is the box's: its CPU counts, and the stop ends it.
      e = assert_raise(Ruby::Box::Stopped) { box.eval("Ractor.new { loop {} }.join") }
      assert_match(/CPU budget/, e.message)
      Thread.new { sleep 0.3; box.stop }
      assert_raise(Ruby::Box::Stopped) { box.eval("Ractor.new { sleep }.join") }
      sleep 0.5
      assert_equal 1, Ractor.count

      assert_equal :left, box.eval("Thread.new { loop {} }; :left")
      sleep 0.1
      assert_equal [Thread.current], Thread.list
      assert_equal 2, box.eval("1 + 1")
    end;
  end

  def test_restricted_box_counts_no_cpu_for_a_thread_not_started_yet
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true, timeout: 60)
    begin;
      require "tmpdir"
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 60, memory_bytes: 1 << 50)
      # Threads made one after another, so the box's CPU is often read while one has not started on its native
      # thread yet, whose time cannot be read: that thread has used nothing, not the whole budget.
      code = "e = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1.5; " \
             "while Process.clock_gettime(Process::CLOCK_MONOTONIC) < e; 50.times.map { Thread.new { } }.each(&:join); end; :ok"
      2.times { assert_equal :ok, box.eval(code) }
    end;
  end

  def test_restricted_box_starts_from_the_standard_streams
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      r, w = IO.pipe
      $stdout = w
      $stderr = w
      first = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 27)
      first.eval("puts 'k'; warn 'k'; nil") # Kernel's output before the box reads $stdout or $stderr
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 27)
      ino = ->(io) { [io.stat.dev, io.stat.ino] }
      assert_equal [ino.(STDOUT), ino.(STDERR), ino.(STDIN)],
                   box.eval("[$stdout, $stderr, $stdin].map { [_1.stat.dev, _1.stat.ino] }")
      box.eval("print 'x'; $stdout.flush; nil")
      box.eval("Thread.new { raise %q{died} }.join rescue nil; nil") # a thread's report of the exception it died of
      w.close
      assert_equal "", r.read
    end;
  end

  def test_restricted_box_keeps_its_own_standard_streams
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      main_out, main_err = $stdout, $stderr
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 26)
      box.eval(<<~'RUBY')
        class Sink
          attr_reader :s
          def initialize = @s = +""
          def write(*a) = a.sum { (@s << _1.to_s; _1.to_s.bytesize) }
        end
      RUBY

      assert_equal "a\nb:c\nd", box.eval("$stdout = Sink.new; puts 'a'; print 'b'; p :c; $>.write('d'); $stdout.s")
      assert_equal true, box.eval("$>.equal?($stdout)")
      assert_equal "w\n", box.eval("$stderr = Sink.new; warn 'w'; $stderr.s")
      assert_same main_out, $stdout
      assert_same main_err, $stderr

      # Other boxes share the Ractor's streams.
      plain = Ruby::Box.new
      assert_same main_out, plain.eval("$stdout")
    end;
  end

  def test_restricted_box_journals_writes
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |root|
        project = File.join(root, "project")
        journal = File.join(root, "journal")
        Dir.mkdir(project)
        Dir.mkdir(journal)
        File.write(File.join(project, "a.txt"), "before")
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26, journal: journal)
        box.eval("File.write('a.txt', 'one'); File.write('a.txt', 'two'); File.write('b.txt', 'new'); File.delete('b.txt')")
        box.eval("File.write('a.txt', 'three')")
        index = File.readlines(File.join(journal, "index"), chomp: true).map { it.split("\t") }
        assert_equal [["0", "file", "a.txt"], ["1", "absent", "b.txt"], ["2", "file", "a.txt"]], index.map { [it[0], it[1], it[3]] }
        assert_equal "before", File.read(File.join(journal, "0"))
        assert_equal "two", File.read(File.join(journal, "2"))
        assert_raise(ArgumentError) { Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26, journal: project) }
      end
    end;
  end

  def test_restricted_box_reads_installed_gems
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |project|
        box = Ruby::Box.new(project: project, cpu_seconds: 10, memory_bytes: 1 << 28)
        assert_equal "[1]", box.eval("require 'json'; JSON.generate([1])")
        if defined?(Gem)
          assert_raise(Errno::EACCES) { box.eval("File.write(File.join(Gem.dir, 'box-test-probe'), 'x')") }
        end
      end
    end;
  end

  def test_ruby_prism_and_allowed_extensions_in_every_box
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |project|
        boxes = 2.times.map { Ruby::Box.new(project: project, cpu_seconds: 10, memory_bytes: 1 << 28) }
        boxes.each_with_index do |box, i|
          assert_equal true, box.eval("class Ruby::Prism::Node; def mark#{i} = 1; end; Ruby::Prism.parse('1 + 1').success?")
        end
        assert_equal [true, false], boxes[0].eval("n = Ruby::Prism.parse('1').value; [n.respond_to?(:mark0), n.respond_to?(:mark1)]")
        refute_respond_to Ruby::Prism.parse("1").value, :mark0
        assert_raise(SecurityError) { boxes[0].eval("require 'objspace'") }
      end
    end;
  end

  def test_restricted_box_keeps_the_source_of_its_code
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |project|
        File.write(File.join(project, "lib.rb"), "def from_file = 1\n")
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)
        assert_equal [1, 1, 1], box.eval(<<~'RUBY')
          require_relative "lib"
          def here = 1
          eval("def nested = 1")
          %i[from_file here nested].map { RubyVM::InstructionSequence.of(method(_1)).script_lines.nil? ? 0 : 1 }
        RUBY
        assert_raise(SyntaxError) { box.eval("def (") }
        assert_raise(SecurityError) { box.eval("RubyVM.keep_script_lines = true") }
        assert_nil RubyVM::InstructionSequence.compile("1").script_lines
        assert_equal false, RubyVM.keep_script_lines
      end
    end;
  end

  def test_box_image_helpers
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 5, memory_bytes: 1 << 26)
      assert_equal "ok", box.eval(<<~'RUBY')
        module A; class B; def f = 1; attr_reader :r; attr_writer :w; alias g f; define_method(:h) { 2 }; P = -> { 1 }; end; end
        I = Ruby::Box::Image
        raise "iseq" unless I.method_info(A::B.instance_method(:f)) == [:iseq, nil, [A::B, A]]
        raise "attr" unless I.method_info(A::B.instance_method(:r)) == [:attr_reader, :@r]
        raise "writer" unless I.method_info(A::B.instance_method(:w=)) == [:attr_writer, :@w]
        raise "bmethod" unless I.method_info(A::B.instance_method(:h))[0] == :bmethod
        raise "nesting" unless I.proc_nesting(A::B::P) == [A::B, A]
        x = 1
        levels = [1].map { |i| I.env_levels(binding).first(2).map { [_2, _3] } }.first
        raise "levels #{levels}" unless levels[0] == [[:i], [1]] && levels[1][0].first(2) == [:x, :levels] && levels[1][1][0] == 1
        iseq = RubyVM::InstructionSequence.of(A::B::P)
        raise "node" unless I.node_id(iseq).is_a?(Integer)
        "ok"
      RUBY
    end;
  end

  def test_box_image_round_trip
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      make = -> { Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 10, memory_bytes: 1 << 28).tap { _1.eval('require "box/image"') } }
      turn = ->(box, code, n) { box.eval("TOPLEVEL_BINDING.eval(#{code.dump}, 'turn-#{n}.rb', 1)") }
      a = make.()
      turn.(a, <<~'RUBY', 1)
        module Fmt; def self.show(b) = "<#{b.v}>"; end
        class Box; attr_reader :v; def initialize(v) = @v = v; def to_s = Fmt.show(self); X = 9; def x = X; end
        module A; class B; def self.make = new; def f(n) = n + C; C = 1; end; end
        def helper(a) = a * 2
        alias helper2 helper
        class << self; def on_main = :main; end
        Point = Struct.new(:x, :y) { def sum = x + y }
        Pair = Data.define(:a, :b)
        %i[one two].each { |n| define_method(n) { n } }
        module Greet; def greet = "hi #{name}"; end
        class Person; include Greet; attr_accessor :name; def initialize(n) = @name = n; end
        class String; def shout = upcase + "!"; end
        LIMIT = 7
        n = :top # the same name as the block's local that one and two close over
        rate = 2
        double = ->(x) { x * rate }
        memo = Hash.new { |h, k| h[k] = k * 2 }
        memo[1]
        def make_counter
          n = 0
          [-> { n += 1 }, -> { n }]
        end
        inc, get = make_counter
        inc.()
        list = [1]
        list << list
        holder = { list: list, again: list, box: Box.new(3), pt: Point.new(1, 2), pair: Pair.new(a: 1, b: 2) }.freeze
        @ivar = { a: "s".freeze }
        anon = Class.new { def hi = :anon }
        obj = anon.new
        set = Set[1, 2]
        io = $stdout
        up = :upcase.to_proc
        [1].each { |i| @inner = -> { i * 10 } }
      RUBY
      bytes, losses = a.eval("Ruby::Box::Image.dump(TOPLEVEL_BINDING)")
      assert_equal [["io", "IO cannot be kept"]], losses
      b = make.()
      b.const_set(:IMAGE, bytes)
      assert_equal [], b.eval("Ruby::Box::Image.load(IMAGE, TOPLEVEL_BINDING)")
      expected = ["<4>", 9, 2, 4, 6, :main, 3, 2, :one, :two, "hi x", "A!", 7, 6, 2, 8, 1, 2, 2, true, true, true, true,
                  3, true, :anon, 2, nil, "A", 10]
      check = <<~'RUBY'
        rate = 3
        [Box.new(4).to_s, Box.new(1).x, A::B.make.f(1), helper(2), helper2(3), on_main, Point.new(1, 2).sum,
         Pair.new(a: 1, b: 2).b, one, two, Person.new("x").greet, "a".shout, LIMIT, double.(2), memo[1], memo[4],
         get.(), inc.(), get.(), holder[:list].equal?(holder[:again]), list.equal?(list[1]), holder.frozen?,
         @ivar[:a].frozen?, holder[:box].v, holder[:pt].is_a?(Point), obj.hi, set.size, defined?(io), up.("a"),
         @inner.()]
      RUBY
      assert_equal expected, turn.(b, check, 2)
      again, = b.eval("Ruby::Box::Image.dump(TOPLEVEL_BINDING)")
      c = make.()
      c.const_set(:IMAGE, again)
      assert_equal [], c.eval("Ruby::Box::Image.load(IMAGE, TOPLEVEL_BINDING)")
      assert_equal [2, "A!", 6], turn.(c, "[get.(), 'a'.shout, double.(2)]", 3)
      big, losses = a.eval("TOPLEVEL_BINDING.eval('big = \"x\" * 100_000'); Ruby::Box::Image.dump(TOPLEVEL_BINDING, limit: 50_000)")
      assert_equal [["big", "the image passed its size limit"], ["io", "IO cannot be kept"]], losses.sort
      assert_operator big.bytesize, :<, 50_000
    end;
  end

  def test_restricted_box_follows_links_only_below_its_project
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |dir|
        project = File.join(dir, "p")
        Dir.mkdir(project)
        Dir.mkdir(File.join(project, "sub"))
        File.write(File.join(project, "sub", "in.txt"), "in")
        File.write(File.join(dir, "out.txt"), "out")
        File.symlink("sub/in.txt", File.join(project, "inside"))
        File.symlink("sub", File.join(project, "subdir"))
        File.symlink("../out.txt", File.join(project, "climbs"))
        File.symlink("sub/../../out.txt", File.join(project, "climbs_later"))
        File.symlink(File.join(dir, "out.txt"), File.join(project, "absolute"))
        File.symlink("loop_b", File.join(project, "loop_a"))
        File.symlink("loop_a", File.join(project, "loop_b"))
        File.symlink("sub/new.txt", File.join(project, "to_new"))
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)
        assert_equal ["in", "in", true], box.eval('[File.read("inside"), File.read("subdir/in.txt"), File.exist?("subdir/in.txt")]')
        %w[climbs climbs_later absolute].each do |name|
          assert_raise(Errno::EXDEV, name) { box.eval("File.read(#{name.dump})") }
          assert_equal false, box.eval("File.exist?(#{name.dump})"), name
        end
        assert_raise(Errno::ELOOP) { box.eval('File.read("loop_a")') }
        box.eval('File.write("to_new", "made")')
        assert_equal "made", File.read(File.join(project, "sub", "new.txt"))
        assert_equal "out", File.read(File.join(dir, "out.txt"))
      end
    end;
  end

  def test_a_box_inside_a_restricted_box_with_rubygems
    assert_separately([ENV_ENABLE_BOX, "--enable-gems"], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      assert defined?(Gem)
      box = Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 10, memory_bytes: 1 << 28)
      assert_equal [3, "Gem::Requirement"], box.eval('b = Ruby::Box.new; [b.eval("1 + 2"), b.eval("Gem::Requirement.name")]')
      assert_raise(SecurityError) { box.eval('Ruby::Box.new.eval("Ruby::Box.main")') }
    end;
  end

  def test_every_box_has_ruby_prism_whole
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      code = <<~'RUBY'
        v = Class.new(Ruby::Prism::Visitor) { def visit_integer_node(n) = (@ints << n.value; super) }.new
        v.instance_variable_set(:@ints, [])
        Ruby::Prism.parse("a = 1 + 2").value.accept(v)
        lines = Ruby::Prism.parse("a\nb").tap(&:mark_newlines!).value.statements.body
        [v.instance_variable_get(:@ints), Ruby::Prism::Dispatcher.name, lines.map(&:newline_flag?)]
      RUBY
      expected = [[1, 2], "Ruby::Prism::Dispatcher", [true, true]]
      boxes = 2.times.map { Ruby::Box.new(project: Dir.tmpdir, cpu_seconds: 10, memory_bytes: 1 << 28) }
      boxes.each { assert_equal expected, _1.eval(code) }
      assert_equal expected, boxes[0].eval("Ruby::Box.new.eval(#{code.dump})")
      assert_equal "Ruby::Prism::Visitor", Ruby::Prism::Visitor.name
    end;
  end

  def test_modules_a_box_loads_are_named_as_at_the_top_level
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |dir|
        dir = File.realpath(dir)
        file = File.join(dir, "k.rb")
        File.write(file, "module K; class C; end; D = Data.define(:x); end\nclass E; end\n")
        make = -> { Ruby::Box.new(project: dir, cpu_seconds: 10, memory_bytes: 1 << 28).tap { _1.eval('require "box/image"') } }
        box = make.()
        box.load(file)
        assert_equal ["K", "K::C", "K::D", "E"], box.eval("[K.name, K::C.name, K::D.name, E.name]")
        assert_equal true, box.eval("Object.const_get(:K).equal?(K)")
        File.write(file, "module K; def self.all = 1; P = proc { 2 }; end\n")
        box.load(file)
        assert_equal [true, true], box.eval("[Ruby::Box::Image.method_info(K.method(:all).unbind)[2] == [K], " \
                                            "Ruby::Box::Image.proc_nesting(K::P) == [K]]")
        # A file the box loads is baseline once marked: an image of the session holds only what came after.
        box.eval("Ruby::Box::Image.mark; TOPLEVEL_BINDING.eval('y = K.all')")
        bytes, losses = box.eval("Ruby::Box::Image.dump(TOPLEVEL_BINDING)")
        assert_equal [], losses
        fresh = make.()
        fresh.load(file)
        fresh.eval("Ruby::Box::Image.mark")
        fresh.const_set(:IMAGE, bytes)
        assert_equal [], fresh.eval("Ruby::Box::Image.load(IMAGE, TOPLEVEL_BINDING)")
        assert_equal 1, fresh.eval("TOPLEVEL_BINDING.local_variable_get(:y)")
      end
    end;
  end

def test_an_image_restores_what_it_can_when_a_class_changed_since
  assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
  begin;
    require "tmpdir"
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      file = File.join(dir, "k.rb")
      File.write(file, "class Hits < Array; end\nclass Gone; end\n")
      make = -> { Ruby::Box.new(project: dir, cpu_seconds: 10, memory_bytes: 1 << 28).tap { _1.eval(%q{require "box/image"}) } }
      box = make.()
      box.load(file)
      box.eval("Ruby::Box::Image.mark; TOPLEVEL_BINDING.eval(%q{h = Hits[1, 2]; held = [h]; g = Gone.new; keep = 5})")
      bytes, losses = box.eval("Ruby::Box::Image.dump(TOPLEVEL_BINDING)")
      assert_equal [], losses
      # Loaded at boot, the same file has changed since: Hits is no longer an Array, and Gone is gone.
      File.write(file, "class Hits; end\n")
      fresh = make.()
      fresh.load(file)
      fresh.eval("Ruby::Box::Image.mark")
      fresh.const_set(:IMAGE, bytes)
      failed = fresh.eval("Ruby::Box::Image.load(IMAGE, TOPLEVEL_BINDING)").sort
      assert_equal ["local g", "local h", "local held"], failed.map(&:first)
      assert_equal "Hits is no longer a kind of Array", failed.assoc("local h")[1]
      assert_equal [5, nil], fresh.eval("TOPLEVEL_BINDING.eval(%q{[keep, h]})")
    end
  end;
end

  def test_restricted_box_keeps_git_read_only_wherever_a_path_leads
    assert_separately([ENV_ENABLE_BOX], __FILE__, __LINE__, "#{<<~"begin;"}\n#{<<~'end;'}", ignore_stderr: true)
    begin;
      require "tmpdir"
      Dir.mktmpdir do |dir|
        project = File.join(dir, "p")
        Dir.mkdir(project)
        Dir.mkdir(File.join(project, ".git"))
        head = File.join(project, ".git", "HEAD")
        File.write(head, "ref\n")
        File.chmod(0o644, head)
        File.symlink(".git", File.join(project, "g"))
        File.symlink(".git/HEAD", File.join(project, "head"))
        File.symlink(".", File.join(project, "here"))
        box = Ruby::Box.new(project: project, cpu_seconds: 5, memory_bytes: 1 << 26)
        assert_equal "ref\n", box.eval('File.read("g/HEAD")')
        ['File.write("g/HEAD", "x")', 'File.truncate("head", 0)', 'File.chmod(0o777, "g/HEAD")', 'File.delete("g/HEAD")',
         'File.rename("here/.git", "moved")', 'File.link(".git/HEAD", "h")', 'File.write("g/new", "x")'].each do |code|
          assert_raise(Errno::EACCES, code) { box.eval(code) }
        end
        require "rbconfig"
        set_rb = File.join(RbConfig::CONFIG["rubylibdir"], "set.rb")
        assert_raise(Errno::EACCES) { box.eval("File.link(#{set_rb.dump}, 's')") }
        assert_equal ["ref\n", 0o644], [File.read(head), File.stat(head).mode & 0o777]
        assert_equal ["HEAD"], Dir.children(File.join(project, ".git"))
        box.eval('File.write("ok.txt", "y"); File.delete("head")') # a link into .git can itself be removed
        assert_equal "y", File.read(File.join(project, "ok.txt"))
      end
    end;
  end
end
