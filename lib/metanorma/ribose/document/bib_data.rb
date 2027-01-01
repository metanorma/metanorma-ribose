# frozen_string_literal: true

module Metanorma
  module Ribose
    module Document
      class BibDataExtension <
            Metanorma::Standoc::Document::Metadata::StandardBibDataExtensionType
        attribute :security, :string
        attribute :recipient, :string

        xml do
          element "ext"
          map_element "security", to: :security
          map_element "recipient", to: :recipient
        end
      end

      # The standoc bibdata, plus the Ribose fields of its extension point.
      class BibData < Metanorma::Standoc::Document::Metadata::StandardBibData
        attribute :ext, BibDataExtension

        xml do
          element "bibdata"
          map_element "ext", to: :ext
        end
      end
    end
  end
end
