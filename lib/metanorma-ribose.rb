require "asciidoctor" unless defined? Asciidoctor::Converter
require_relative "metanorma/ribose/converter"
require_relative "metanorma/ribose/cleanup"
require_relative "metanorma/ribose/validate"
require_relative "metanorma/ribose/presentation/base_convert"
require_relative "metanorma/ribose/pdf_convert"
require_relative "metanorma/ribose/presentation/presentation_xml_convert"
require_relative "metanorma/ribose/presentation/xref"
require_relative "metanorma/ribose/version"
require "metanorma-core"

if defined? Metanorma::Registry
  require_relative "metanorma/ribose"
  Metanorma::Registry.instance.register(Metanorma::Ribose::Processor)
end
