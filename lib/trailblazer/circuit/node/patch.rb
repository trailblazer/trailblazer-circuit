module Trailblazer
  class Circuit
    class Node
      module Patch
        module_function

        module Strategy
          def self.call(original_circuit, option_for_patched_child, patched_node_for_original_circuit)
            id = option_for_patched_child.hop[0]

            adds_instruction = [
              id,
              patched_node_for_original_circuit,
              :replace, id
            ]

            Circuit::Adds.(original_circuit, adds_instruction)
          end

          class Leaf < Struct.new(:adds)
            def call(circuit, *)
              Circuit::Adds.(circuit, *adds)
            end
          end
        end

        def call(node, path, adds:, strategy: Strategy, strategy_for_leaf: Strategy::Leaf.new(adds)) # the {:adds} is the user's patch. # TODO: rename to :patch.
          translated_path = translate_path(path, strategy: strategy, strategy_for_leaf: strategy_for_leaf)

          patch_route = translated_path.collect.with_index do |option, index|
            node_for_hop = Node::Introspect.find_path(node, option.hop) || node # FIXME: when the path is []

            set = [
              node,
              node_for_hop,
              translated_path[index + 1], # we need to find the ID for the next patch. in recursive implementation, this was easier.
              option.strategy
            ]

            node = node_for_hop

            set
          end

          # require "trailblazer/developer"

          new_child_node = nil

          patch_route.reverse.collect do |parent_node, node_for_hop, option, strategy|
            puts "@@@@@x #{option.inspect} "
            # Trailblazer::Developer.puts node_for_hop.task, task_wrap: true


            new_circuit = strategy.(node_for_hop.task, option, new_child_node)

            new_child_node = node_for_hop.merge(task: new_circuit)
          end

          return new_child_node
        end

        Option = Struct.new(:hop, :strategy)

        def translate_hop(hop, strategy)
          return hop if hop.is_a?(Option)

          Option[Array(hop), strategy]
        end

        def translate_path(path, strategy_for_leaf:, strategy:)
          *path, leaf = path

          leaf = translate_hop(leaf, strategy_for_leaf)

          translated_path = path.collect do |hop|
            translate_hop(hop, strategy)
          end

          translated_path << leaf

          translated_path
        end
      end # Patch
    end
  end
end
