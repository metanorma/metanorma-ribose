# frozen_string_literal: true

require "metanorma/html/labeller"

module Metanorma
  module Ribose
    module Document
      # Project Ribose's section designation and individual list items
      # alongside the shared Document labeller's numbered elements.
      class Labeller < Metanorma::Html::Labeller
        Lists = Metanorma::Document::Components::Lists
        ORDERED = %w[alphabet arabic roman alphabet_upper roman_upper].freeze
        UNORDERED = %w[list_item_unordered list_item_unordered_level2
                       list_item_unordered_level3].freeze

        def initialize(...)
          @item_ids = {}.compare_by_identity
          @sections = []
          @list_depth = 0
          super
        end

        def label_for(element)
          super || label_for_id(@item_ids[element])
        end

        private

        # An explicit LADL number is literal. Format the author's starting
        # position with the same sequence as an automatically numbered item.
        def prepare_profile(profile)
          @item_sequences = {}
          profile.to_h.fetch("instances").each do |instance|
            next unless instance["type"] == "Labeller"

            props = instance["properties"]
            next unless props["context"] == { "ref" => "ListContext" }

            @item_sequences[props["type"]] = props.dig("sequence", "ref")
          end
          super
        end

        def project(element, **)
          list = element.is_a?(Lists::UnorderedList)
          @list_depth += 1 if list
          node = super
          add_items(node, element) if list
          @sections << node["id"] if section_clause?(element, node)
          node
        ensure
          @list_depth -= 1 if list
        end

        def section_clause?(element, node)
          %w[clause subclause].include?(node["type"]) &&
            attribute_value(element, :type) == "section"
        end

        # Keep the normal clause sequence (including introduction zero and
        # nested numbers). Only the designation changes for a typed section.
        def label_document(profile, content, labels)
          numbered = super
          return numbered if @sections.empty?

          tree = { "id" => content["id"], "type" => "document",
                   "context" => "DocumentContext",
                   "children" => section_nodes(numbered) }
          numbered.merge(super(profile, tree, labels)) do |_id, clause, section|
            section_caption(clause, section)
          end
        end

        def section_nodes(numbered)
          @sections.filter_map do |id|
            label = numbered[id] or next
            { "id" => id, "type" => "section", "number" => label.hierarchical }
          end
        end

        # Presentation XML emits one autonum marker per path component.
        # Keep the last segment for that marker; the caption uses the path.
        def section_caption(clause, section)
          parts = section.to_h.merge(sequence_value: clause.sequence_value,
                                     position: clause.position)
          section.class.new(**parts)
        end

        def add_items(node, list)
          type = item_type(list) or return

          node["context"] = "ListContext"
          start = list_start(list)
          Array(list.listitem).each_with_index do |item, index|
            child = item_node(item, type)
            child["number"] = item_number(type, start + index) if start
            node["children"] << child
          end
        end

        def list_start(list)
          return unless list.is_a?(Lists::OrderedList)

          start = Integer(list.start.to_s, 10, exception: false)
          start unless start == 1
        end

        def item_node(item, type)
          id = node_id(item)
          @item_ids[item] = id unless item.id
          { "id" => id, "type" => type, "children" => [] }
        end

        def item_number(type, position)
          return position.to_s unless position.positive?

          Kaleidl.sequence_value(@item_sequences.fetch(type), position)
        end

        def item_type(list)
          unless list.is_a?(Lists::OrderedList)
            return UNORDERED[(@list_depth - 1) % UNORDERED.size]
          end

          # Other explicit formats (boxed, Japanese, renderer-specific)
          # keep their presentation markers and autonum references.
          style = list.type || ORDERED[(@list_depth - 1) % ORDERED.size]
          level = ORDERED.index(style) or return
          "list_item_ordered_level#{level + 1}"
        end
      end
    end
  end
end
