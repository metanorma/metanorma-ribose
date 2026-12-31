require "metanorma/presentation"
require "metanorma/generic/init"
require_relative "base_convert"
require_relative "metadata"
require_relative "xref"

module Metanorma
  module Ribose
    module Presentation
    module Init
      def metadata_init(lang, script, locale, labels)
        @meta = Metadata.new(lang, script, locale, labels)
      end

      def xref_init(lang, script, _klass, labels, options)
        host = XrefHost.new(language: lang, script: script)
        @xrefs = Xref.new(lang, script, host, labels, options)
      end

      def i18n_init(lang, script, locale, i18nyaml = nil)
        @i18n = Metanorma::I18n.new(
          lang, script, locale: locale, i18nyaml: [i18nyaml,
          Metanorma::Ribose.configuration.i18nyaml, @i18nyaml]
        )
      end
    end

    # Xref host: Ribose converter behaviour without an output-format stack
    class XrefHost < Metanorma::Generic::XrefHost
      include BaseConvert
      include Init
    end
  end
end
end
