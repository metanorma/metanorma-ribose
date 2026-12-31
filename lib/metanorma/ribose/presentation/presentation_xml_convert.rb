require_relative "init"
require "metanorma/presentation"
require "metanorma-generic"

module Metanorma
  module Ribose
    module Presentation
    class XMLConvert < Metanorma::Generic::PresentationXMLConvert
      def presentation_xml_converter
        self.class.new(language: @lang, script: @script)
      end
      def annex_delim(_elem)
        "<br/><br/>"
      end

      def middle_title(docxml); end

      def termsource_label(elem, sources)
        elem.replace(l10n("<strong>#{@i18n.source}</strong>: #{sources}"))
      end

      def designation_expression_boldface(desgn, name); end

      def preface_rearrange(doc)
        preface_move(doc.xpath(ns("//preface/abstract")),
                     %w(foreword executivesummary introduction clause acknowledgements), doc)
        preface_move(doc.xpath(ns("//preface/foreword")),
                     %w(executivesummary introduction clause acknowledgements), doc)
        preface_move(doc.xpath(ns("//preface/executivesummary")),
                     %w(introduction clause acknowledgements), doc)
        preface_move(doc.xpath(ns("//preface/introduction")),
                     %w(clause acknowledgements), doc)
        preface_move(doc.xpath(ns("//preface/acknowledgements")),
                     %w(), doc)
      end

      def ul_label_list(_elem)
        %w(&#x6f; &#x2014; &#x2022;)
      end

      def ol_label_template(_elem)
        super
          .merge({
                   alphabet: %{%<span class="fmt-label-delim">.</span>},
                   arabic: %{%<span class="fmt-label-delim">.</span>},
                   roman: %{%<span class="fmt-label-delim">.</span>},
                 })
      end

      include Init
    end
  end
end
end
