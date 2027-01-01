# frozen_string_literal: true

require "metanorma-generic"

module Metanorma
  module Ribose
    module Document
      autoload :Root, "metanorma/ribose/document/root"
      autoload :Renderer, "metanorma/ribose/document/renderer"
    end
  end
end

require "metanorma-core"

# The new HTML engine finds a flavor's document model and renderer through
# the metanorma-core flavor table. Without this entry a ribose document
# cannot be rendered by the document engine at all.
if defined?(Metanorma::Core::Flavors)
  Metanorma::Core::Flavors.register(
    Metanorma::Core::Flavor.new(
      name: :ribose,
      gem: "metanorma-ribose",
      model_root: Metanorma::Ribose::Document::Root,
      pubid_module: nil,
      renderers: { html: lambda do |_document, **_options|
        Metanorma::Ribose::Document::Renderer
      end },
    ),
  )
end

# The flavor owns its HTML theme (themes/ribose/theme.yaml).
begin
  require "metanorma/html"
  Metanorma::Html::Theme.register_themes_dir(File.expand_path("themes", __dir__))
rescue LoadError
  # metanorma-document is not available; the theme stays unregistered
end
