# frozen_string_literal: true

require "date"
require "liquid"
require "metanorma/document"

module Metanorma
  module Ribose
    module Document
      class Builder < ::Metanorma::Document::Builder
        # The Ribose generic bibliographic record: the Relaton Bib item
        # built from the document attributes and the Ribose flavor
        # configuration (organization names and abbreviations, the doctype
        # vocabulary and publication stages).
        class Bibdata
          B = ::Relaton::Bib

          def self.build(document, node:, converter: nil)
            new(document, node, converter).build
          end

          def initialize(document, node, converter)
            @document = document
            @node = node
            @converter = converter
          end

          def build
            item = B::ItemData.new(
              type: "standard",
              title: titles,
              docidentifier: identifiers,
              docnumber: docnumber,
              date: dates,
              contributor: contributors,
              edition: edition,
              version: version,
              language: [attr("language") || "en"],
              script: [attr("script") || Metanorma::Utils.default_script(attr("language"))],
              status: status,
              copyright: copyright,
              keyword: keywords,
              ext: extension,
            )
            item.schema_version = nil
            item
          end

          private

          def attr(name)
            @node&.attr(name.to_s)
          end

          def configuration
            Metanorma::Ribose.configuration
          end

          def default_publisher
            configuration.organization_name_long.to_s
          end

          def organization_name_short
            configuration.organization_name_short.to_s
          end

          # ---- titles --------------------------------------------------------

          def titles
            list = []
            language = attr("language") || "en"
            title = attr("title")
            unless title.nil? || title.empty?
              add_title(list, title, language, "main") unless attr("title-#{language}")
            end
            title_attributes(list, language)
            if list.empty?
              document_title = @document&.title
              unless document_title.nil? || document_title.to_s.empty?
                add_title(list, document_title, language, "main")
              end
            end
            list
          end

          def title_attributes(list, _language)
            keys = @node ? @node.attributes.keys : []
            keys.each do |key|
              match = /\Atitle-(.+)\z/.match(key.to_s) or next
              remainder = match[1]
              type, lang = remainder.split("-", 2)
              if lang.nil?
                lang = type
                type = "main"
              end
              add_title(list, attr("title-#{remainder}"), lang, type)
            end
          end

          def add_title(list, text, language, type)
            return if text.nil? || text.to_s.empty?

            list << B::Title.new(type: type,
                                 content: Metanorma::Utils.smartformat(text.to_s),
                                 language: language)
          end

          # ---- identifiers ---------------------------------------------------

          def identifiers
            if (value = attr("docidentifier"))
              content = render_identifier_template(value.to_s).strip
              return [] if content.empty?

              [B::Docidentifier.new(type: metadata_id_primary_type,
                                    content: format_identifier(content),
                                    primary: true)]
            elsif attr("docnumber")
              [B::Docidentifier.new(type: metadata_id_primary_type,
                                    content: format_identifier(primary_identifier),
                                    primary: true)]
            else
              []
            end
          end

          def format_identifier(content)
            ::Metanorma::Document::Builder::Source::AsciiDoc
              .replacements(content.to_s).strip
          end

          def render_identifier_template(value)
            return value unless value.include?("{{") || value.include?("{%")

            ::Liquid::Template.parse(value).render(identifier_template_context)
          end

          def identifier_template_context
            context = {}
            if @node
              @node.attributes.keys.each do |key|
                context[key.to_s.tr("-", "_")] = presence(attr(key))
              end
            end
            context["doctype_abbr"] = presence(doctype_abbreviation)
            context["docnumeric"] = presence(docnumber)
            context["edition"] = presence(attr("edition"))
            context["draft"] = presence(version&.content)
            context["bibdata"] = {
              "status" => {
                "stage" => {
                  "abbreviation" => presence(attr("docstage-abbrev")),
                },
              },
            }
            empty_strings_to_nil(context)
          end

          def empty_strings_to_nil(value)
            case value
            when Hash
              value.transform_values { |v| empty_strings_to_nil(v) }
            when Array
              value.map { |v| empty_strings_to_nil(v) }
            when String
              value.empty? ? nil : value
            else
              value
            end
          end

          def docnumber
            presence(attr("docnumber"))
          end

          def dates
            list = []
            %w(published accessed created implemented obsoleted confirmed
               updated corrected issued circulated unchanged received
               vote-started vote-ended announced).each do |type|
              add_date(list, type, attr("#{type}-date"))
            end
            if @node
              @node.attributes.keys.each do |key|
                next unless key.to_s == "date" || /^date_\d+$/.match?(key.to_s)

                type, date = attr(key).to_s.split(" ", 2)
                add_date(list, type, date) if type && date
              end
            end
            add_date(list, "updated", attr("revdate"))
            list
          end

          def add_date(list, type, value)
            return if value.nil? || value.to_s.empty?

            list << B::Date.new(type: type, at: value.to_s)
          end

          def primary_identifier
            part, subpart = attr("partnumber")&.split("-")
            id = attr("docnumber").to_s
            id += "-#{part}" if part
            id += "-#{subpart}" if subpart
            id
          end

          def metadata_id_primary_type
            attr("publisher_abbr") || attr("publisher") || organization_name_short
          end

          # ---- contributors --------------------------------------------------

          def contributors
            list = []
            if attr("corporate-author")
              list.concat(org_contributors(["corporate-author"], "author"))
            else
              list.concat(org_contributors(%w[publisher pub], "author",
                                           default: default_publisher))
            end
            list.concat(committee_contributors)
            list.concat(org_contributors(%w[publisher pub], "publisher",
                                         default: default_publisher))
            list.concat(org_contributors(["sponsor"], "enabler"))
            list.concat(org_contributors(["authorizer"], "authorizer"))
            list
          end

          def org_contributors(sources, role, default: nil)
            source = Array(sources).find { |name| attr(name) }
            names = if source
                      split_csv(attr(source))
                    else
                      default.nil? || default.empty? ? [] : [default]
                    end
            names.compact.map do |name|
              contributor(role, organization: organization(name, source))
            end
          end

          def committee_contributors
            types = Array(configuration.committee_types || "committee")
            stated = types.select do |type|
              !attr(type).nil? || !attr("#{type}-number").nil?
            end
            return [] if stated.empty?

            agency = attr("corporate-author") || attr("publisher") ||
              default_publisher
            subdivisions = stated.filter_map { |type| committee_subdivision(type) }
            [contributor(
              "author", description: "committee",
                        organization: B::Organization.new(
                          name: [typed_string(organization_name(agency))],
                          subdivision: subdivisions,
                        ),
            )]
          end

          def committee_subdivision(type)
            name = attr(type).to_s
            number = attr("#{type}-number")
            return nil if name.empty? && (number.nil? || number.empty?)

            identifier = committee_identifier(type, number)
            B::Subdivision.new(
              type: type.tr("-", " ").sub(/\Aapproval /, "").capitalize,
              subtype: attr("#{type}-type"),
              name: name.empty? ? [] : [typed_string(name)],
              identifier: identifier,
            )
          end

          def committee_identifier(type, number)
            return [] if number.nil? || number.empty?

            prefix = attr("#{type}-type") || default_committee_code(type)
            prefix = "" if prefix == "Other"
            code = "#{prefix} #{number}".strip
            [B::OrganizationType::Identifier.new(content: code)]
          end

          def default_committee_code(type)
            { "technical-committee" => "TC", "subcommittee" => "SC",
              "workgroup" => "WG" }.fetch(type.to_s) { "Committee" }
          end

          def contributor(role, organization: nil, description: nil)
            B::Contributor.new(
              role: [B::Contributor::Role.new(
                type: role,
                description: description ? [B::LocalizedMarkedUpString.new(content: description)] : [],
              )],
              organization: organization,
            )
          end

          def organization(name, source = nil)
            name = name.to_s
            source ||= organization_attribute_source(name)
            abbreviation = organization_abbreviation(name, source)
            logo = organization_logo(source)
            B::Organization.new(
              name: [typed_string(organization_name(name))],
              abbreviation: abbreviation.empty? ? nil : B::LocalizedString.new(content: abbreviation),
              logo: logo ? [logo] : [],
            )
          end

          def organization_attribute_source(name)
            %w[corporate-author copyright-holder publisher pub sponsor authorizer]
              .find do |key|
                value = attr(key).to_s
                !value.empty? && split_csv(value).include?(name)
              end
          end

          def organization_abbreviation(name, source = nil)
            if source
              value = attr("#{source}_abbr")
              return value.to_s if !value.nil? && !value.empty?
            end
            long = configuration.organization_name_long.to_s
            short = configuration.organization_name_short.to_s
            return short if !long.empty? && !short.empty? && long == name.to_s

            abbrev = attr("#{name}_abbr") unless long == name.to_s
            abbrev.to_s
          end

          # The organization logo document attribute: a bare image path,
          # or an image macro value `PATH[Alt text]` / `image:PATH[Alt
          # text]` carrying the alt text (metanorma-pdfa#86). The
          # converter's parser is the shared one the standoc front end
          # uses for document-attribute images.
          def organization_logo(source)
            return nil if source.nil? || source.empty?

            logo = attr("#{source}_logo").to_s
            return nil if logo.empty?

            attrs = logo_image_attributes(logo)
            path = attrs[:src].to_s
            return nil if path.empty?

            mime = ::MIME::Types.type_for(path).first.to_s
            inline = ::Metanorma::Document::Builder::SvgImages.inline_content(
              path, attr("docdir") || Dir.pwd,
            )
            image = ::Metanorma::Document::Relaton::LogoImage.new(
              src: path, mimetype: mime, inline_svg: inline, alt: attrs[:alt],
            )
            B::Logo.new(image: image)
          end

          def logo_image_attributes(logo)
            return @converter.document_attribute_image_attrs(logo) if @converter

            { src: logo }
          end

          def organization_name(name)
            long = configuration.organization_name_long.to_s
            short = configuration.organization_name_short.to_s
            if !long.empty? && !short.empty? && short == name.to_s
              long
            else
              name.to_s
            end
          end

          def typed_string(content)
            B::TypedLocalizedString.new(content: content)
          end

          # ---- edition, version, language, status ----------------------------

          def edition
            value = attr("edition")
            return nil if value.nil? || value.empty?

            B::Edition.new(content: value)
          end

          def version
            draft = attr("version")
            draft = attr("draft") if draft.nil? || draft.to_s.empty?
            draft = attr("revdate") if draft.nil? || draft.to_s.empty?
            return nil if draft.nil? || draft.to_s.empty?

            B::Version.new(content: draft)
          end

          def status
            stage = attr("status") || attr("docstage") ||
              configuration.default_stage || "published"
            abbreviation = attr("docstage-abbrev")
            substage = attr("docsubstage") || attr("substage")
            iteration = attr("iteration")
            B::Status.new(
              stage: B::Status::Stage.new(content: stage,
                                          abbreviation: abbreviation),
              substage: (substage.nil? || substage.empty? ? nil : B::Status::Stage.new(content: substage)),
              iteration: (iteration.nil? || iteration.empty? ? nil : iteration),
            )
          end

          # ---- copyright, keywords, extension --------------------------------

          def copyright
            holder = %w[copyright-holder publisher pub].find { |name| attr(name) }
            names = holder ? split_csv(attr(holder)) : []
            names = [default_publisher] if names.empty?
            year = (attr("copyright-year") || Date.today.year).to_s
            names.map do |name|
              B::Copyright.new(
                from: year,
                owner: [B::ContributionInfo.new(
                  organization: organization(name, holder),
                )],
              )
            end
          end

          def keywords
            Array(split_csv(attr("keywords"))).map do |keyword|
              ::Metanorma::Document::Relaton::Keyword.new(content: keyword)
            end
          end

          def doctype
            keys = configuration.doctypes ? configuration.doctypes.keys : []
            value = attr("doctype")
            value = nil if value.to_s.empty? || value == "article"
            value ||= configuration.default_doctype || keys.first || "standard"
            if !keys.empty? && !keys.include?(value)
              value = configuration.default_doctype || keys.first
            end
            value
          end

          def doctype_abbreviation
            attr("doctype-abbrev") ||
              (configuration.doctypes ? configuration.doctypes[doctype] : nil)
          end

          def extension
            B::Ext.new(
              doctype: B::Doctype.new(content: doctype,
                                      abbreviation: doctype_abbreviation),
              subdoctype: presence(attr("docsubtype")),
              flavor: (@converter&.backend&.to_s || "ribose"),
              ics: [],
              structuredidentifier: [],
            )
          end

          def presence(value)
            value.nil? || value.empty? ? nil : value
          end

          def split_csv(value)
            return [] if value.nil? || value.empty?

            value.split(/,\s*/).map(&:strip).reject(&:empty?)
          end
        end
      end
    end
  end
end
