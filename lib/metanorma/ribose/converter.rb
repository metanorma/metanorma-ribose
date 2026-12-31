require "metanorma-standoc"
require "metanorma-generic"

module Metanorma
  module Ribose
    class Converter < Metanorma::Generic::Converter
      register_for "ribose"

      def sectiontype(node, level = true)
        ret = sectiontype1(node)
        ret1 = sectiontype_streamline(ret)
        return ret1 if ret1 == "symbols and abbreviated terms"
        return ret1 if ret1 == "executive summary"
        return nil unless !level || node.level == 1
        return nil if @seen_headers.include? ret

        @seen_headers << ret
        ret1
      end

      def make_preface(xml, sect)
        if xml.at("//foreword | //introduction | //acknowledgements | "\
                  "//clause[@preface] | //executivesummary")
          preface = sect.add_previous_sibling("<preface/>").first
          f = xml.at("//foreword") and preface.add_child f.remove
          f = xml.at("//executivesummary") and preface.add_child f.remove
          f = xml.at("//introduction") and preface.add_child f.remove
          move_clauses_into_preface(xml, preface)
          f = xml.at("//acknowledgements") and preface.add_child f.remove
        end
        make_abstract(xml, sect)
      end

      def configuration
        Metanorma::Ribose.configuration
      end

      def presentation_xml_converter(node)
        Metanorma::Ribose::Presentation::XMLConvert
          .new(html_extract_attributes(node)
          .merge(output_formats: ::Metanorma::Ribose::Processor.new.output_formats))
      end

      # HTML comes from the document-model engine (metanorma-core); the old
      # IsoDoc HTML converter is removed.
      def html_converter(node)
        Metanorma::Core::Isodoc.create(
          :ribose, presxml: false, html_engine: :document,
                lang: node&.attr("language") || "en",
                script: (node && html_extract_attributes(node)[:script]) ||
                  "Latn",
                fonts: document_fonts(node)
        )
      end

      def pdf_converter(node)
        node.attr("no-pdf") and return nil
        Metanorma::Ribose::PdfConvert.new(pdf_extract_attributes(node))
      end

      # Asciidoctor's own outputs step asks for a Word converter and names a
      # .doc file: it gets the shared DOCX converter, which writes .docx.
      def doc_converter(_node)
        DocxOutput
      end

      # Answers the converter call made by the outputs step
      module DocxOutput
        def self.convert(presxml, _file, _debug, outname)
          Metanorma::Ribose::Processor.write_docx(presxml, outname)
        end
      end
    end
  end
end

require_relative "log"
