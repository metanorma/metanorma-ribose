require "metanorma/output"
require_relative "presentation/init"

module Metanorma
  module Ribose
    # A {Converter} implementation that generates PDF HTML output, and a
    # document schema encapsulation of the document for validation
    class PdfConvert < Metanorma::Generic::PdfConvert
      def presentation_xml_converter
        Presentation::XMLConvert.new(language: @lang, script: @script)
      end

      def initialize(options)
        @libdir = File.expand_path("../../isodoc/ribose", __dir__)
        super
      end

      include Presentation::BaseConvert
      include Presentation::Init
    end
  end
end
