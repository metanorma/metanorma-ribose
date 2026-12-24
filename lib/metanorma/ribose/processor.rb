require "metanorma/processor"
require "metanorma/docx"

module Metanorma
  module Ribose
    class Processor < Metanorma::Generic::Processor
      DOCX_LOCK = Mutex.new

      # The name written always ends in .docx: DOCX content never goes into
      # a .doc file. A compile asking for doc and docx runs both in parallel
      # threads on the same file, hence the lock.
      def self.write_docx(presxml, outname)
        DOCX_LOCK.synchronize do
          Metanorma::Docx.convert(presxml, outname.sub(/\.doc\z/, ".docx"))
        end
      end

      def configuration
        Metanorma::Ribose.configuration
      end

      def output_formats
        super.merge(
          html: "html",
          doc: "docx",
          docx: "docx",
          pdf: "pdf",
        )
      end

      # Metanorma::Docx reads presentation XML: without this the compile
      # hands :doc and :docx the semantic XML, which has no fmt-* renderings.
      def use_presentation_xml(ext)
        %i[doc docx].include?(ext) || super
      end

      def version
        "Metanorma::Ribose #{Metanorma::Ribose::VERSION}"
      end

      def output(isodoc_node, inname, outname, format, options = {})
        options_preprocess(options)
        case format
        when :html
          fonts = { body: options[:bodyfont], header: options[:headerfont],
                    monospace: options[:monospacefont] }.compact
          Metanorma::Core::Isodoc.create(
            :ribose, presxml: false, html_engine: :document,
                  lang: options[:language] || "en",
                  script: options[:script] || "Latn",
                  fonts: fonts.empty? ? nil : fonts
          ).convert(inname, isodoc_node, nil, outname)
        when :doc, :docx
          # :doc is another name for :docx, through the shared converter.
          self.class.write_docx(isodoc_node || inname, outname)
        when :pdf
          IsoDoc::Ribose::PdfConvert.new(options)
            .convert(inname, isodoc_node, nil, outname)
        when :presentation
          IsoDoc::Ribose::PresentationXMLConvert.new(options)
            .convert(inname, isodoc_node, nil, outname)
        else
          super
        end
      end
    end
  end
end
