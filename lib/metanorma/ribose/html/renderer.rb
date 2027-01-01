# frozen_string_literal: true

module Metanorma
  module Ribose
    module Html
      # The standard page, with the cover lines of a Ribose document. Tastes
      # on the Ribose base have themes of their own and keep the shared cover.
      class Renderer < Metanorma::Html::StandardRenderer
        def render_coverpage(doc)
          return super unless ribose_theme? && doc.bibdata

          bibdata = doc.bibdata
          ext = safe_attr(bibdata, :ext)
          assigns = front_matter_assigns(doc).merge(
            "draft_note" => cover_draft_note(bibdata),
            "classification" => safe_attr(ext, :security),
            "classification_label" =>
              chrome_string("classification", "Classification"),
            "recipient" => safe_attr(ext, :recipient),
            "recipient_label" => chrome_string("recipient", "Recipient"),
          )
          render_liquid("cover.html.liquid", assigns)
        end

        # "Ribose Group Inc. Report": the type line names the publisher of
        # the document, by its abbreviation if it has one.
        def cover_publisher_prefix(bibdata)
          return super unless ribose_theme?

          names = Array(safe_attr(bibdata, :contributor)).filter_map do |c|
            cover_publisher_name(c)
          end
          names.empty? ? super : names.join("/")
        end

        private

        def ribose_theme?
          theme.publisher_name == "Ribose"
        end

        def cover_publisher_name(contributor)
          return unless publisher?(contributor)

          org = safe_attr(contributor, :organization)
          cover_abbreviation(org) || cover_subdivision_name(org)
        end

        # metanorma has this after 3.6.30. It is repeated here so that the
        # cover also renders with the older releases the gemspec allows.
        def cover_subdivision_name(subdivision)
          Array(safe_attr(subdivision, :name)).each do |name|
            text = cover_date_text(name) ||
              Array(safe_attr(name, :content)).join
            return text.strip unless text.strip.empty?
          end
          nil
        end

        def publisher?(contributor)
          Array(safe_attr(contributor, :role))
            .any? { |role| safe_attr(role, :type) == "publisher" }
        end

        def cover_abbreviation(org)
          abbreviation = safe_attr(org, :abbreviation)
          text = cover_date_text(abbreviation) ||
            Array(safe_attr(abbreviation, :content)).join
          text.strip unless text.strip.empty?
        end

        # "(draft 2018-10-08)", as the title page wrote it beside the number.
        def cover_draft_note(bibdata)
          version = safe_attr(bibdata, :version)
          draft = cover_draft(version) or return
          details = [draft, cover_revdate(bibdata, version)].compact.uniq
          "(#{chrome_string('draft_label', 'draft')} #{details.join(', ')})"
        end

        def cover_draft(version)
          [safe_attr(version, :draft), safe_attr(version, :content)]
            .map { |text| Array(text).join.strip }.find { |text| !text.empty? }
        end

        def cover_revdate(bibdata, version)
          updated = Array(safe_attr(bibdata, :date))
            .find { |date| safe_attr(date, :type) == "updated" }
          safe_attr(version, :revision_date) ||
            cover_date_text(safe_attr(updated, :on))
        end
      end
    end
  end
end
