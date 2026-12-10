module Trailblazer
  class Circuit
    class Node
      module Patch
        module_function

        module Strategy
          # def self.call(original_circuit, option_for_patched_child, patched_node_for_original_circuit)
          def self.call(original_circuit, patched_child_node, hop)
            id, _ = hop
            puts id.inspect

            adds_instruction = [
              id,
              patched_child_node,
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
          hops = translate_path(path, strategy: strategy, strategy_for_leaf: strategy_for_leaf)

          patch(node, hops)
        end

        def patch(node, remaining_hops)
          option_to_child, *remaining_hops = remaining_hops

          hop_to_child, strategy = option_to_child.to_a

          new_child_node =
            if remaining_hops.any?
              child_node = Node::Introspect.find_path(node, hop_to_child)

              patch(child_node, remaining_hops)
            else
              nil
            end

          node = patch_node_with_strategy(node, strategy, hop_to_child, new_child_node)
        end

        def patch_node_with_strategy(node, strategy, hop_to_child, new_child_node)
          new_circuit = strategy.(node.task, new_child_node, hop_to_child)

          new_node = node.merge(task: new_circuit)
        end


        Option = Struct.new(:hop, :strategy)

        def translate_hop(hop, strategy)
          return hop if hop.is_a?(Option)

          Option[Array(hop), strategy]
        end

        def translate_path(path, strategy_for_leaf:, strategy:)
          translated_path = path.collect do |hop|
            translate_hop(hop, strategy)
          end

          leaf = translate_hop(nil, strategy_for_leaf)

          [*translated_path, leaf]
        end
      end # Patch
    end
  end
end
