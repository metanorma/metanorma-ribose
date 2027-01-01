# frozen_string_literal: true

require "metanorma/html/standard_renderer"
require_relative "labeller"

module Metanorma
  module Ribose
    module Document
      class Renderer < Metanorma::Html::StandardRenderer
        class Blocks < Metanorma::Html::Renderers::BlockRenderer
          MARKERLESS_TYPES = %w[none nobullet no-bullet].freeze

          # IsoDoc has already applied the document's marker preferences.
          # Read the original semx text before HTML substitutes LADL numbers.
          def list_label(item)
            if item.fmt_name
              marker = Metanorma::Document::PlainText.call(item.fmt_name)
              return marker unless marker.empty?
            end
            coordinator.numbering&.local_for(item)
          end

          # With no LADL markers the browser would supply its own numbers.
          def render_list_with_attached_notes(list, items, tag, attrs, placed)
            if tag == "ol" && MARKERLESS_TYPES.include?(list.type) &&
                !attrs.include?('class="mn-labeled-list"')
              attrs += element_attrs(class: "mn-labeled-list")
            end
            super
          end
        end

        def initialize
          super
          @block_renderer = Blocks.new(self)
        end

        private

        def flavor_numbering
          build_labeller(Metanorma::Html::LabelProfile.path_for(:ribose), nil)
        rescue StandardError => e
          record_render_warning("Ribose numbering skipped: #{e.message}")
          nil
        end

        def build_labeller(path, labels)
          return if path.to_s.empty? || presentation_fragment?

          Labeller.new(path, root: @document, labels: labeller_vocab(labels))
        end
      end
    end
  end
end
