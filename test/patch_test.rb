require "test_helper"

class PatchTest < Minitest::Spec
  let(:my_exec_context) { T.def_tasks(:a, :b, :c, :d, :e, success_signal: nil) }

  it "what" do
    my_pipe = Trailblazer::Circuit::Builder.Pipeline(
      [:a, my_exec_context.method(:a)],
      [:b, my_exec_context.method(:b)],
    )

    my_outer_pipe = Trailblazer::Circuit::Builder.Pipeline(
      [:c, my_exec_context.method(:c)],
      [:ab, my_pipe, Trailblazer::Circuit::Processor],
    )

    my_top_node = Trailblazer::Circuit.Builder(
      [:d, my_exec_context.method(:d)],
      [:abc, my_outer_pipe, Trailblazer::Circuit::Processor],
    )

    # patch on the top pipe itself.
    my_new_top_node = Trailblazer::Circuit::Node::Patch.(
      my_top_node,
      [],
      adds: [
        [
          :e,
          Trailblazer::Circuit::Node[my_exec_context.method(:e), Trailblazer::Circuit::Task::Adapter::LibInterface], # TODO: provide shortcut from Builder.
          :replace, :d
        ]
      ]
    )

    adds = [
        [
          :e,
          Trailblazer::Circuit::Node[my_exec_context.method(:e), Trailblazer::Circuit::Task::Adapter::LibInterface],
          :after, :c
        ]
      ]

    # patch two levels down.
    node_two_levels_patched = Trailblazer::Circuit::Node::Patch.(
      my_top_node,
      [
        :abc,
      ],
      adds: [
        [
          :e,
          Trailblazer::Circuit::Node[my_exec_context.method(:e), Trailblazer::Circuit::Task::Adapter::LibInterface],
          :after, :c
        ]
      ]
    )
# raise
# puts "yooooo"
    # patch three levels down.
    node_three_levels_patched = Trailblazer::Circuit::Node::Patch.(
      my_top_node,
      [:abc, :ab],
      adds: [
        [
          :e,
          Trailblazer::Circuit::Node[my_exec_context.method(:e), Trailblazer::Circuit::Task::Adapter::LibInterface],
          :after, :a
        ]
      ]
    )

    assert_run node: my_top_node, seq: [:d, :c, :a, :b]
    assert_run node: my_new_top_node, seq: [:e, :c, :a, :b]
    assert_run node: node_two_levels_patched, seq: [:d, :c, :e, :a, :b]
    assert_run node: node_three_levels_patched, seq: [:d, :c, :a, :e, :b]
  end

  it "with something like Topology, we can hop over several ID segments
via :strategy we can configure how the changes are applied to the current task.
in this example, we only iterate from Topology to Topology. in the dsl gem, this approach is used.
this tests {Patch.()}'s {:strategy} option.
" do
    my_leaf_strategy = Struct.new(:adds) do
      def call(topology, child_node, hop_to_child)
        new_circuit = Trailblazer::Circuit::Adds.(topology.circuit, *adds)

        topology.class.new(new_circuit)
      end
    end

    def my_patch_strategy_for_topology(topology, child_node, hop_to_child)
      tw_id, op_id = hop_to_child
      # we're mimicking the structure of a DSL Topology where a "step" is
      #
      #   tw
      #   |-- call_task
      #
      # that's why we have to do two hops of Adds.(). The real Topology does that
      # in #step, too.
      tw = topology.to_h.fetch(:nodes).fetch(tw_id)

      tw = Trailblazer::Circuit::Adds.(tw.task, [op_id, child_node, :replace, op_id])

      node = Trailblazer::Circuit::Node[tw, Trailblazer::Circuit::Processor]

      # normally, we'd do step ..., replace: target here
      new_circuit = Trailblazer::Circuit::Adds.(topology.circuit, [tw_id, node, :replace, tw_id])

      topology.class.new(new_circuit)
    end

    my_topology_class = Struct.new(:circuit) do
      # Introspect API.
      def to_h = {nodes: circuit.nodes}

      # Acts-as-circuit
      def start_tuple = circuit.start_tuple
      def resolve(*args) = circuit.resolve(*args)
    end

    _, my_pipe = T.pipe(nil,
      T.pipe(:tw_Create,
        :in_a,
        [:Create, my_topology_class.new(
          T.pipe(nil,
            :tw_b,
            T.pipe(:tw_Validate, # task_wrap
              :in,
              [:Validate, my_topology_class.new(
                T.pipe(nil, # call_task
                  :tw_e,
                  T.pipe(:tw_verify,
                    :f, # call_task
                    :out,
                  )
                )[1]
              )]
            ),
          )[1]),]
        )
      )
    # )

    my_top_topology = my_topology_class.new(my_pipe)
    my_top_node = Trailblazer::Circuit::Node[my_top_topology, Trailblazer::Circuit::Processor]

      # we traverse through the Activity and retrieve a particular nested thing (like :tw_Validate and :tw_verify), change that,
    # and then let the traversed Activity recompute from its "top" level.
    # this implies knowledge about the Activity's altering interface.
    my_segments = [[:tw_Create, :Create], [:tw_Validate, :Validate]]

    my_adds = [
      [
        :tw_confirm,
        Trailblazer::Circuit::Node[T.def_task(:tw_confirm, success_signal: nil), Trailblazer::Circuit::Task::Adapter::LibInterface],
        :before, :tw_verify
      ]
    ]

    my_patched_topology_node = Trailblazer::Circuit::Node::Patch.(
      my_top_node,
      my_segments,
      adds: nil,
      strategy: method(:my_patch_strategy_for_topology),
      strategy_for_leaf: my_leaf_strategy.new(my_adds),
    )
    assert_equal my_patched_topology_node.task.class, my_topology_class
    assert_equal my_patched_topology_node.task.to_h[:nodes].fetch(:tw_Create).task.nodes.fetch(:Create).task.is_a?(my_topology_class), true

    assert_run node: my_top_node, seq: [:in_a, :tw_b, :in, :tw_e, :f, :out], terminus: Object
    assert_run node: my_patched_topology_node, seq: [:in_a, :tw_b, :in, :tw_e, :tw_confirm, :f, :out], terminus: Object
  end
end

class PatchUnitTest < Minitest::Spec
  it "what" do
    path = [:model]

    assert_equal Trailblazer::Circuit::Node::Patch.translate_path(path, strategy: Object, strategy_for_leaf: Module),
      [
        Trailblazer::Circuit::Node::Patch::Option[[:model], Object],
        Trailblazer::Circuit::Node::Patch::Option[[], Module],
      ]
  end

  it do
    path = [[:model, :"task_wrap.call_task"]]

    assert_equal Trailblazer::Circuit::Node::Patch.translate_path(path, strategy: Object, strategy_for_leaf: Module),
      [
        Trailblazer::Circuit::Node::Patch::Option[[:model, :"task_wrap.call_task"], Object],
        Trailblazer::Circuit::Node::Patch::Option[[], Module],
      ]
  end

  it do
    path = [[:model, :"task_wrap.call_task"], :block_activity]

    assert_equal Trailblazer::Circuit::Node::Patch.translate_path(path, strategy: Object, strategy_for_leaf: Module),
      [
        Trailblazer::Circuit::Node::Patch::Option[[:model, :"task_wrap.call_task"], Object],
        Trailblazer::Circuit::Node::Patch::Option[[:block_activity], Object],
        Trailblazer::Circuit::Node::Patch::Option[[], Module],
      ]
  end
end
