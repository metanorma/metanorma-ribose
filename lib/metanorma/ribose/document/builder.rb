# frozen_string_literal: true

require "liquid"
require "yaml"
require "metanorma/document"
require "metanorma/standoc"

module Metanorma
  module Ribose
    module Document
      # Builds the Ribose document model (the Standoc/Generic semantics)
      # from the Ceradoc CoreModel: the preface, numbered clauses, terms
      # and definitions, annexes, references, boilerplate and the
      # Ribose/PDFA bibliographic record as a Relaton item.
      class Builder < ::Metanorma::Document::Builder
        S = ::Metanorma::Standoc::Document::Sections
        T = ::Metanorma::Standoc::Document::Terms
        C = ::Metanorma::Document::Components
        CORE = ::Ceradoc::CoreModel

        # A section logical node rebuilt from the CoreModel heading levels:
        # children are logical sections or raw block/tree nodes, in
        # document order.
        Logical = Struct.new(:node, :children)

        autoload :Bibdata, "#{__dir__}/builder/bibdata"

        def build_body(root, body)
          root.annex ||= []

          add_preamble(root, body)
          nodes = Array(body).reject { |node| node.is_a?(CORE::PreambleElement) }
          entries = logical_tree(nodes)
          first_section = entries.index { |entry| entry.is_a?(Logical) }
          prelude = first_section ? entries[0...first_section] : entries
          leading = prelude.reject do |node|
            node.is_a?(CORE::Bibliography) ||
              node.is_a?(CORE::BibliographyEntry) ||
              node.is_a?(CORE::HeaderElement) ||
              node.is_a?(CORE::FrontmatterBlock) || comment?(node)
          end
          unless leading.empty?
            leading_ids = leading.map(&:object_id)
            entries = entries.reject { |entry| leading_ids.include?(entry.object_id) }
            add_preamble_blocks(root, leading)
          end
          prefetch_bibliography(entries)
          entries.each_with_index do |entry, index|
            at = "document/#{index}"
            if entry.is_a?(Logical)
              add_section(root, entry, at)
            elsif entry.is_a?(CORE::Bibliography)
              add_references(root, entry,
                             normative: normative_references?(entry), path: at)
            elsif entry.is_a?(CORE::HeaderElement) ||
                entry.is_a?(CORE::FrontmatterBlock) || comment?(entry)
              next
            else
              loose = loose_section(root)
              block(loose, entry, at)
            end
          end
          add_boilerplate(root)
          root
        end

        private

        # Resolve every bibliography entry before the body is built: body
        # cross references to bibliography anchors become erefs carrying the
        # entry's citation label.
        def prefetch_bibliography(entries)
          Array(entries).each do |entry|
            case entry
            when Logical
              prefetch_bibliography(entry.children)
              prefetch_bibliography(Array(entry.node.children))
            when CORE::Bibliography
              Array(entry.entries).each { |item| resolve_entry(item) }
            when CORE::BibliographyEntry
              resolve_entry(entry)
            when CORE::SectionElement, CORE::PreambleElement
              prefetch_bibliography(Array(entry.children))
            end
          end
        end

        def loose_section(root)
          @loose_section ||= begin
            clause = S::ClauseSection.new(id: "_#{Metanorma::Utils.random_uuid}")
            append(root.sections, "clause", clause)
          end
        end

        # ---- document structure ---------------------------------------------

        def add_section(root, logical, path)
          node = logical.node
          type = clause_type(node)
          style = attribute_value(node, "style")

          if type&.type == "introduction"
            add_introduction(root, logical, path)
          elsif type&.type == "foreword" || style == "foreword"
            add_foreword(root, logical, path)
          elsif style == "appendix"
            add_annex(root, logical, path)
          elsif type&.type == "normative-references"
            add_references(root, logical, normative: true, path: path)
          elsif type&.type == "bibliography" || style == "bibliography"
            add_references(root, logical, normative: false, path: path)
          elsif type&.type == "terms" || style == "glossary"
            add_terms_clause(root, logical, path)
          elsif style == "index"
            nil
          else
            append(root.sections, "clause", build_clause(logical, path))
          end
        end

        def add_introduction(root, logical, path)
          root.preface ||= S::Preface.new
          root.preface.introduction =
            build_content_section(logical, path, obligation: "informative")
        end

        def add_foreword(root, logical, path)
          root.preface ||= S::Preface.new
          root.preface.foreword =
            build_content_section(logical, path, obligation: "informative")
        end

        # A document preamble before the first section is the legacy
        # <preface><foreword>: its first block's block title is superseded by
        # the flavor's foreword label (section_names cleanup).
        def add_preamble(root, body)
          preambles = Array(body).select do |node|
            node.is_a?(CORE::PreambleElement)
          end
          return if preambles.empty?

          children = preambles.flat_map do |node|
            list = Array(node.children)
            if list.empty? && !node.content.to_s.empty?
              list = [CORE::ParagraphBlock.new(id: node.id,
                                               content: node.content)]
            end
            list
          end
          add_preamble_blocks(root, children)
        end

        def add_preamble_blocks(root, children, path = "document/preamble")
          children = Array(children).reject { |child| comment?(child) }
          return if children.empty?

          foreword = S::ContentSection.new(
            id: "_#{Metanorma::Utils.random_uuid}", obligation: "informative",
          )
          label = document_label("foreword")
          unless label.nil? || label.empty?
            foreword.title = title_element(label)
          end
          children.each_with_index do |child, index|
            block(foreword, child, "#{path}/#{index}")
          end
          root.preface ||= S::Preface.new
          root.preface.foreword = foreword
        end

        def document_label(key, language = nil)
          value = custom_i18n_label(key)
          return value unless value.nil?

          super
        end

        def custom_i18n_label(key)
          path = @node&.attr("i18nyaml").to_s
          return nil if path.empty?

          @custom_i18n ||= begin
            full = File.expand_path(path, @node&.attr("docdir") || Dir.pwd)
            File.file?(full) ? (YAML.safe_load_file(full, aliases: true) || {}) : {}
          rescue StandardError
            {}
          end
          value = @custom_i18n[key.to_s]
          value.is_a?(String) ? value.strip : nil
        end

        def add_annex(root, logical, path)
          annex = S::AnnexSection.new(id: "_#{Metanorma::Utils.random_uuid}")
          annex.anchor = authored_anchor(logical.node) if authored_anchor(logical.node)
          annex.obligation = attribute_value(logical.node, "obligation") || "normative"
          annex.title = title_element(logical.node.title)
          add_logical_children(annex, logical, path,
                               clause_name: "clause",
                               obligation: annex.obligation)
          append(root, "annex", annex)
        end

        def add_terms_clause(root, logical, path)
          if terms_entries?(logical)
            return add_terms_entries(root, logical, path)
          end

          clause = S::ClauseSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            type: "terms",
            obligation: attribute_value(logical.node, "obligation") || "normative",
          )
          clause.anchor = authored_anchor(logical.node) if authored_anchor(logical.node)
          clause.title = title_element(logical.node.title)
          register_terms(logical)
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(Logical)
              add_terms_child(clause, child, at)
            elsif child.is_a?(CORE::Bibliography)
              add_references_to(clause, child, normative: false, path: at)
            elsif !comment?(child)
              block(clause, child, at)
            end
          end
          append(root.sections, "clause", clause)
        end

        def terms_entries?(logical)
          Array(logical.children).any? do |child|
            child.is_a?(Logical) && term_entry?(child.node)
          end
        end

        def add_terms_entries(root, logical, path)
          terms = S::TermsSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            obligation: attribute_value(logical.node, "obligation") ||
              "normative",
          )
          terms.anchor = authored_anchor(logical.node) if authored_anchor(logical.node)
          label = document_label("termsdef")
          heading = label.nil? || label.empty? ? logical.node.title : label
          terms.title = title_element(heading)
          register_terms(logical)
          insert_terms_boilerplate(terms)
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(Logical)
              append(terms, "term", build_term(child, at))
            elsif child.is_a?(CORE::Bibliography)
              add_references_to(terms, child, normative: false, path: at)
            elsif !comment?(child)
              block(terms, child, at)
            end
          end
          append(root.sections, "terms", terms)
        end

        def insert_terms_boilerplate(terms)
          return if @terms_boilerplate_done

          @terms_boilerplate_done = true
          [
            document_label("internal_terms_boilerplate"),
            document_label("term_def_boilerplate"),
          ].each_with_index do |text, index|
            next if text.nil? || text.empty?

            snippet_blocks(text).each_with_index do |block_node, i|
              block(terms, block_node,
                    "document/terms/boilerplate/#{index}/#{i}")
            end
          end
        end

        def snippet_blocks(text)
          core = ::Metanorma::Document::Builder::Source.parse(
            text, format: :asciidoc, resolve_includes: false,
          )
          Array(core.children)
        end

        def add_terms_child(clause, logical, path)
          type = clause_type(logical.node)
          style = attribute_value(logical.node, "style")
          if style == "glossary" || type&.type == "definitions" ||
              definitions_title?(logical.node)
            append(clause, "definitions",
                   build_definitions_section(logical, path, type&.variant))
          elsif type&.type == "terms"
            append(clause, "terms", build_terms_section(logical, path))
          else
            append(clause, "clause", build_clause(logical, path))
          end
        end

        def definitions_title?(node)
          title = section_title(node).downcase
          title.include?("abbreviated") || title.include?("symbols")
        end

        def build_terms_section(logical, path)
          terms = S::TermsSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            obligation: attribute_value(logical.node, "obligation") || "normative",
          )
          terms.anchor = authored_anchor(logical.node) if authored_anchor(logical.node)
          terms.title = title_element(logical.node.title)
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(Logical)
              append(terms, "term", build_term(child, at))
            elsif !comment?(child)
              block(terms, child, at)
            end
          end
          terms
        end

        def build_definitions_section(logical, path, variant = nil)
          definitions = S::DefinitionSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            obligation: attribute_value(logical.node, "obligation") || "normative",
          )
          definitions.type = variant || attribute_value(logical.node, "type")
          definitions.anchor = authored_anchor(logical.node) if authored_anchor(logical.node)
          definitions.title = title_element(logical.node.title)
          previous = @in_definitions
          @in_definitions = true
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(Logical)
              block(definitions, child.node, at)
            elsif !comment?(child)
              block(definitions, child, at)
            end
          end
          definitions
        ensure
          @in_definitions = previous
        end

        # A term entry: the title is the preferred designation, the
        # definition blocks become the verbal-definition paragraphs, and
        # designation macros on lone paragraphs become admitted/deprecated
        # designations.
        def build_term(logical, path)
          node = logical.node
          name = section_title(node)
          term = T::Term.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            anchor: term_anchor(node, name),
          )
          term.preferred = [preferred_designation(name)]
          definition_blocks = verbal_blocks(logical, path)
          term.definition = [build_term_definition(definition_blocks, path)] unless definition_blocks.empty?
          add_term_examples(term, logical, path)
          add_term_notes(term, logical, path)
          term
        end

        def preferred_designation(name)
          T::Designation.new(
            expression: T::TermExpression.new(
              name: [T::TermNameElement.new(text: [smart_text(name)])],
            ),
          )
        end

        def verbal_blocks(logical, path)
          logical.children.filter_map.with_index do |child, index|
            next if comment?(child)
            next if child.is_a?(Logical)

            next if designation_paragraph?(child)
            next if term_note_block?(child)
            next if term_example_block?(child)

            child
          end
        end

        def term_example_block?(node)
          node.is_a?(CORE::ExampleBlock)
        end

        def designation_paragraph?(node)
          return false unless node.is_a?(CORE::ParagraphBlock)

          children = Array(node.children)
          children.size == 1 && children.first.is_a?(CORE::TermElement) &&
            %w[preferred alt admitted domain deprecated].include?(
              children.first.format_type.to_s,
            )
        end

        def term_note_block?(node)
          node.is_a?(CORE::AnnotationBlock) &&
            node.annotation_type.to_s.casecmp("note").zero?
        end

        def build_term_definition(blocks, path)
          verbal = T::VerbalExpression.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          blocks.each_with_index do |child, index|
            if child.is_a?(CORE::ParagraphBlock)
              append(verbal, "p", paragraph(child, "#{path}/definition/#{index}"))
            else
              block(verbal, child, "#{path}/definition/#{index}")
            end
          end
          T::TermDefinition.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            verbalexpression: verbal,
          )
        end

        def add_term_examples(term, logical, path)
          logical.children.each_with_index do |child, index|
            next unless term_example_block?(child)

            example = T::TermExample.new(id: id(child, "#{path}/example/#{index}"))
            inlines, blocks = Array(child.children).partition do |c|
              inline_child?(c)
            end
            unless inlines.empty?
              append(example, "p",
                     paragraph(child, "#{path}/example/p", authored: false,
                                                          children: inlines))
            end
            blocks.each_with_index do |c, i|
              block(example, c, "#{path}/example/#{index}/#{i}")
            end
            append(term, "termexample", example)
          end
        end

        def add_term_notes(term, logical, path)
          logical.children.each_with_index do |child, index|
            next unless term_note_block?(child)

            note = T::TermNote.new(id: id(child, "#{path}/note/#{index}"))
            inlines, blocks = Array(child.children).partition do |c|
              inline_child?(c)
            end
            unless inlines.empty?
              append(note, "p",
                     paragraph(child, "#{path}/note/p", authored: false,
                                                      children: inlines))
            end
            blocks.each_with_index do |c, i|
              block(note, c, "#{path}/note/#{index}/#{i}")
            end
            append(term, "termnote", note)
          end
        end

        def build_clause(logical, path)
          node = logical.node
          clause = S::ClauseSection.new(id: "_#{Metanorma::Utils.random_uuid}")
          clause.anchor = authored_anchor(node) if authored_anchor(node)
          clause.obligation = attribute_value(node, "obligation") || "normative"
          type = clause_type(node)
          clause.type = type.type if type && type.type != "terms"
          clause.title = title_element(node.title)
          add_logical_children(clause, logical, path,
                               clause_name: "clause",
                               obligation: clause.obligation)
          clause
        end

        def build_content_section(logical, path, obligation:)
          node = logical.node
          section = S::ContentSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            obligation: obligation,
          )
          section.anchor = authored_anchor(node) if authored_anchor(node)
          section.title = title_element(node.title)
          add_logical_children(section, logical, path,
                               clause_name: "clause", obligation: obligation)
          section
        end

        def add_logical_children(section, logical, path, clause_name:, obligation:)
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(Logical)
              child_section = build_child_section(child, at, obligation: obligation)
              append(section, clause_name, child_section)
            elsif child.is_a?(CORE::Bibliography)
              add_references_to(section, child, normative: false, path: at)
            elsif child.is_a?(CORE::BibliographyEntry)
              next
            elsif comment?(child)
              next
            elsif child.is_a?(CORE::HeaderElement) && child.document_title?
              next
            else
              block(section, child, at)
            end
          end
        end

        def build_child_section(logical, path, obligation:)
          style = attribute_value(logical.node, "style")
          if style == "appendix"
            build_annex_section(logical, path)
          else
            node = logical.node
            clause = S::ClauseSection.new(id: "_#{Metanorma::Utils.random_uuid}")
            clause.anchor = authored_anchor(node) if authored_anchor(node)
            clause.obligation = attribute_value(node, "obligation") || obligation
            clause.title = title_element(node.title)
            add_logical_children(clause, logical, path,
                                 clause_name: "clause",
                                 obligation: clause.obligation)
            clause
          end
        end

        def build_annex_section(logical, path, into: nil)
          node = logical.node
          annex = S::AnnexSection.new(id: "_#{Metanorma::Utils.random_uuid}")
          annex.anchor = authored_anchor(node) if authored_anchor(node)
          annex.obligation = attribute_value(node, "obligation") || "normative"
          annex.title = title_element(node.title)
          add_logical_children(annex, logical, path,
                               clause_name: "clause", obligation: annex.obligation)
          annex
        end

        # ---- references ----------------------------------------------------

        def add_references(root, logical_or_node, normative:, path:)
          logical = logical_or_node.is_a?(Logical) ? logical_or_node : nil
          node = logical ? logical.node : logical_or_node
          section = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: normative,
            obligation: "informative",
          )
          section.anchor = authored_anchor(node) if authored_anchor(node)
          section.title = title_element(node.title)
          section.references ||= []
          add_normative_preface(section, references_entries?(logical_or_node)) if normative
          if logical
            logical.children.each_with_index do |child, index|
              at = "#{path}/#{index}"
              if child.is_a?(CORE::Bibliography)
                add_reference_entries(section, child, at)
              elsif child.is_a?(CORE::BibliographyEntry)
                section.references << bibliography_item(child, at)
              elsif child.is_a?(Logical)
                append(section, "references",
                       add_references_section_from_logical(child, at,
                                                           normative: false))
              elsif comment?(child)
                next
              else
                block(section, child, at)
              end
            end
          elsif node.is_a?(CORE::Bibliography)
            add_reference_entries(section, node, path)
          end
          cleanup_references_section(section)
          root.bibliography ||= S::BibliographySection.new
          root.bibliography.references ||= []
          append(root.bibliography, "references", section)
        end

        def add_references_section_from_logical(logical, path, normative:)
          section = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: normative,
            obligation: "informative",
          )
          section.title = title_element(logical.node.title)
          section.references ||= []
          logical.children.each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(CORE::Bibliography)
              add_reference_entries(section, child, at)
            elsif child.is_a?(CORE::BibliographyEntry)
              section.references << bibliography_item(child, at)
            elsif !child.is_a?(Logical) && !comment?(child)
              block(section, child, at)
            end
          end
          cleanup_references_section(section)
          section
        end

        def add_references_to(section, node, normative:, path:)
          refs = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: normative,
            obligation: "informative",
          )
          refs.title = title_element(node.title)
          refs.references = []
          add_reference_entries(refs, node, path)
          cleanup_references_section(refs)
          append(section, "references", refs)
        end

        def add_reference_entries(section, bibliography, path)
          Array(bibliography.entries).each_with_index do |entry, index|
            track_refid(entry.anchor_name)
            section.references << bibliography_item(entry, "#{path}/#{index}")
          end
        end

        # A bibliography entry resolved to its Relaton record through the
        # shared bibliography resolver (the same resolution the legacy
        # converter performs: Relaton database lookup with the citation
        # and annotation fields as fallback).
        def bibliography_item(entry, _path)
          resolve_entry(entry)
        end

        def normative_references?(node)
          clause_type(node)&.type == "normative-references"
        end

        def bibliography
          @bibliography ||= ::Metanorma::Document::Builder::Bibliography.new(
            @converter, @node, attachments: @extension_attachments,
          )
        end

        def resolve_entry(entry)
          @resolved_entries ||= {}
          @resolved_entries[entry.anchor_name.to_s] ||= begin
            item = bibliography.resolve(entry)
            smartformat_item(item)
            bibitems[entry.anchor_name.to_s] = item
            item
          end
        end

        def smartformat_item(item)
          Array(item.title).each { |title| smartformat_field(title) }
          Array(item.abstract).each { |abstract| smartformat_field(abstract) }
          if item.docnumber.is_a?(String)
            formatted = smartquotes? ? Metanorma::Utils.smartformat(item.docnumber) :
              dumbquote_typography(item.docnumber)
            item.docnumber = formatted unless formatted == item.docnumber
          end
          Array(item.relation).each do |relation|
            smartformat_item(relation.bibitem) if relation.bibitem
          end
          item
        end

        def smartformat_field(field)
          content = field.content
          return unless content.is_a?(String)

          formatted = if smartquotes?
                        Metanorma::Utils.smartformat(content)
                      else
                        dumbquote_typography(content)
                      end
          field.content = formatted unless formatted == content
        end

        def bibitems
          @bibitems ||= {}
        end

        def reference_citation(target)
          bibitem_citeas(target)
        end

        def bibitem_citeas(bibitemid)
          item = bibitems[bibitemid.to_s] or return nil
          formatted_citeas_identifier(citeas_identifier(item))
        end

        def bibliography_identifier(code, type = "Ribose")
          ::Relaton::Bib::Docidentifier.new(type: type, content: code.to_s,
                                            primary: true)
        end

        def references_entries?(logical_or_node)
          if logical_or_node.is_a?(Logical)
            Array(logical_or_node.children).any? do |child|
              if child.is_a?(CORE::Bibliography)
                !Array(child.entries).empty?
              elsif child.is_a?(CORE::BibliographyEntry)
                true
              elsif child.is_a?(CORE::ParagraphBlock)
                child.content.to_s.lstrip.start_with?("* [[[")
              else
                false
              end
            end
          else
            logical_or_node.is_a?(CORE::Bibliography) &&
              !Array(logical_or_node.entries).empty?
          end
        end

        def add_normative_preface(references, has_entries)
          label = document_label(has_entries ? "norm_with_refs_pref" : "norm_empty_pref")
          return if label.nil? || label.empty?

          append(references, "p",
                 paragraph(CORE::ParagraphBlock.new(content: label),
                           "document/references/preface"))
        end

        def bibliography_data(document)
          Bibdata.build(document, node: @node, converter: @converter)
        end

        # ---- section identity and titles -----------------------------------

        def attribute_value(node, name)
          if node.is_a?(::Metanorma::Document::Builder::Attributes)
            value = node.attr(name.to_s)
            return value.to_s unless value.nil?
          end
          return unless node.is_a?(CORE::SectionElement)

          entry = Array(node.attributes&.entries).find do |item|
            item.key.to_s == name.to_s
          end
          entry&.value&.to_s
        end

        def section_title(node)
          node.title.to_s.gsub(/<[^<>]+>/, "").strip
        end

        def clause_type(node)
          ::Metanorma::Document::ClauseTypes.default.type_for(
            section_title(node), language: document_language
          )
        end

        def document_language
          @node&.attr("language")
        end

        def title_element(text)
          value = title_text(text)
          return nil if value.empty?

          title = C::Inline::TitleWithAnnotationElement.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          title_content(title, value)
          title
        end

        def title_content(title, text)
          text.split(/(<<[^<>]+>>)/).each do |part|
            next if part.empty?

            match = /\A<<([^,<>]+)(?:,([^<>]+))?>>\z/.match(part)
            if match
              xref = C::Inline::XrefElement.new(target: match[1].strip)
              if match[2] && !match[2].strip.empty?
                xref.display_text = C::Inline::DisplayTextElement.new(
                  text: [smart_text(match[2].strip)],
                )
              end
              append(title, "xref", xref)
            else
              append(title, "#text", part)
            end
          end
        end

        # ---- CoreModel section tree repair ---------------------------------

        # Ceradoc's AsciiDoc parser nests a same-level sibling heading as a
        # child of the preceding heading; the stream of sections and blocks
        # is still in document order, so rebuild the tree from heading
        # levels.
        def logical_tree(nodes)
          root_children = []
          stack = []
          each_stream_event(nodes) do |kind, node|
            if kind == :section
              entry = Logical.new(node, [])
              level = node.level.to_i
              stack.pop while stack.any? && stack.last[0] >= level
              if stack.empty?
                root_children << entry
              else
                stack.last[1].children << entry
              end
              stack << [level, entry]
            elsif stack.empty?
              root_children << node
            else
              stack.last[1].children << node
            end
          end
          root_children
        end

        def each_stream_event(nodes, &block)
          Array(nodes).each do |node|
            if node.is_a?(CORE::SectionElement)
              block.call(:section, node)
              each_stream_event(node.children, &block)
            elsif node.is_a?(CORE::PreambleElement)
              preamble_events(node, &block)
            else
              block.call(:node, node)
            end
          end
        end

        def preamble_events(node, &block)
          children = Array(node.children)
          if children.empty? && !node.content.to_s.empty?
            block.call(:node, CORE::ParagraphBlock.new(id: node.id,
                                                       content: node.content))
          else
            each_stream_event(children, &block)
          end
        end

        def authored_anchor(node)
          anchor = node.id.to_s
          return nil if anchor.empty?
          return nil if @generated_section_ids.include?(anchor)

          anchor
        end

        # ---- terms ---------------------------------------------------------

        def register_terms(logical)
          each_logical_node(logical) do |node|
            next unless node.is_a?(Logical)

            parent = node.node
            next unless term_entry?(parent)

            name = section_title(parent)
            anchor = term_anchor(parent, name)
            register_term_designation(name, anchor, designation: name)
            designation_aliases(node).each do |alias_name|
              register_term_designation(alias_name, anchor, designation: name)
            end
          end
        end

        def each_logical_node(entry, &block)
          Array(entry.children).each do |child|
            next unless child.is_a?(Logical)

            block.call(child)
            each_logical_node(child, &block)
          end
        end

        def term_entry?(node)
          style = attribute_value(node, "style")
          return false if %w[.nonterm .terms .boilerplate].include?(style)
          return false if definitions_title?(node)

          type = clause_type(node)
          !%w[terms definitions].include?(type&.type)
        end

        def designation_aliases(logical)
          Array(logical.children).flat_map do |child|
            designation_names(child)
          end
        end

        def designation_names(node)
          return [] unless node.is_a?(CORE::ParagraphBlock)

          Array(node.children).filter_map do |part|
            next unless part.is_a?(CORE::TermElement)

            %w[preferred alt admitted].include?(part.format_type.to_s) && part.content.to_s
          end.compact
        end

        def term_anchor(node, name)
          @term_anchors ||= {}
          @term_anchors[node.object_id] ||= unique_anchor("term", name)
        end

        # ---- blocks --------------------------------------------------------

        # A literal block (a `....` preformatted block): a `<pre>` in the
        # enclosing block when the model admits one; a plantuml diagram
        # source has no rendered image on the model front end.
        def block(parent, node, path)
          return if comment?(node)

          if node.is_a?(CORE::LiteralBlock)
            return literal_block(parent, node, path)
          elsif node.is_a?(CORE::PassBlock)
            return pass_block(parent, node, path)
          elsif node.is_a?(CORE::ExampleBlock) &&
              parent.is_a?(C::AncillaryBlocks::ExampleBlock)
            Array(node.children).each_with_index do |child, index|
              block(parent, child, "#{path}/nested/#{index}")
            end
            return
          end

          super
        end

        # The `[stem] ++++ ... ++++` pass blocks are formula blocks in the
        # document's stem notation.
        def pass_block(parent, node, path)
          label = @node&.attr("stem")
          content = node.content.to_s
          if label.to_s.empty? || content.lstrip.match?(/\A<(?:!--|\/?[A-Za-z])/)
            return passthrough_block(parent, node, path)
          end

          notation = label.to_s == "latexmath" ? "latex" : label.to_s
          notation = "asciimath" if notation == "stem"
          stem_block = CORE::StemBlock.new(language: notation,
                                           content: node.content)
          stem = stem_element(stem_block, "true", path)
          formula = C::AncillaryBlocks::FormulaBlock.new(
            id: id(node, path), stem: stem, unnumbered: true,
          )
          append(parent, "formula", formula)
        end

        def literal_block(parent, node, path)
          return unless parent.class.attributes.key?(:literal_blocks)

          text = node.content || Array(node.lines).join("\n")
          literal = C::AncillaryBlocks::LiteralBlock.new(
            id: id(node, path), text: [text],
          )
          append(parent, "pre", literal)
        end

        # A source listing: the listing text is the `<body>` element and
        # the document's `:block-unnumbered:` attribute marks the listing
        # unnumbered.
        def sourcecode_block(parent, node, path)
          unless Array(node.callouts).empty?
            unsupported(node, path, "source callouts")
          end
          text = node.content || Array(node.lines).join("\n")
          code = C::AncillaryBlocks::SourcecodeBlock.new(
            id: id(node, path), lang: node.language,
          )
          unless text.nil? || text.empty?
            code.body = C::AncillaryBlocks::SourcecodeBody.new(text: [text])
          end
          code.unnumbered = true if unnumbered_block?("sourcecode")
          code.linenums = "true" if sourcecode_linenums?(node)
          keep = node.attr("keep-lines-together").to_s
          code.keep_lines_together = keep unless keep.empty?
          name = title_text(node.title) if node.title
          unless name.nil? || name.empty?
            code.name = C::Inline::NameWithIdElement.new(
              id: "_#{Metanorma::Utils.random_uuid}", text: name,
            )
          end
          append(parent, "sourcecode", code)
        end

        def unnumbered_block?(kind)
          value = @node&.attr("block-unnumbered").to_s
          value.split(/[,\s]+/).include?(kind)
        end

        def sourcecode_linenums?(node)
          return true if @node&.attr("source-linenums-option") == "true"

          Array(node.element_attributes).any? do |attribute|
            attribute.value.to_s.split(/[,\s]+/).include?("linenums")
          end
        end

        # A table whose cells accept the AsciiDoc block and formatting cell
        # styles (`a|`, `s|`, `e|`, ...), building the blocks inside an
        # AsciiDoc cell and the inline content otherwise.
        CELL_BLOCK_STYLES = %w[asciidoc a literal l verse v].freeze

        def table(node, path)
          result = C::Tables::TableBlock.new(
            id: "_#{Metanorma::Utils.random_uuid}", width: node.width,
          )
          result.unnumbered = true if unnumbered_option?(node)
          klass = node.attr("class").to_s
          result.class_attr = klass unless klass.empty?
          result.anchor = node.id if node.id && !node.id.to_s.empty?
          name = node.title.to_s if node.title
          unless name.nil? || name.empty?
            result.name = title_name_element(node.title, "#{path}/name")
          end
          unsupported(node, path, "table grid") if node.grid
          columns = ::Metanorma::Document::Builder::TableColumns.parse(node.cols)
          if columns.size > 1
            result.colgroup = C::Tables::ColGroupElement.new(
              col: columns.map do |column|
                C::Tables::ColElement.new(
                  width: ::Metanorma::Document::Builder::TableColumns.width_string(column.percentage),
                )
              end,
            )
          end
          thead = nil
          tbody = C::Tables::TableBodySection.new
          tfoot = nil
          with_footnote_scope(Object.new) do
            Array(node.rows).each_with_index do |row, i|
              row_style = row.attr("tr-style").to_s
              tr = C::Tables::TextTableRow.new(
                id: "_#{Metanorma::Utils.random_uuid}",
                style: (row_style.empty? ? nil : row_style),
              )
              row_header = row.header
              row_footer = row.attr("footer").to_s == "true"
              Array(row.cells).each_with_index do |cell, j|
                header = cell.header || row_header || cell.style == "h"
                cell_klass = header ? C::Tables::HeaderTableCell : C::Tables::TextTableCell
                cell_style = cell.attr("td-style").to_s
                td = cell_klass.new(
                  id: "_#{Metanorma::Utils.random_uuid}",
                  colspan: cell.colspan, rowspan: cell.rowspan,
                  align: cell.alignment || "left",
                  valign: cell.vertical_alignment || "top",
                  style: (cell_style.empty? ? nil : cell_style),
                )
                table_cell_content(td, cell, "#{path}/#{i}/#{j}",
                                   header: header)
                append(tr, header ? "th" : "td", td)
              end
              if row_header
                thead ||= C::Tables::TableHeadSection.new
                append(thead, "tr", tr)
              elsif row_footer
                tfoot ||= C::Tables::TableFootSection.new
                append(tfoot, "tr", tr)
              else
                append(tbody, "tr", tr)
              end
            end
          end
          result.thead = thead if thead
          result.tbody = tbody
          result.tfoot = tfoot if tfoot
          result
        end

        def table_cell_content(td, cell, path, header: false)
          children = Array(cell.children)
          block_style = CELL_BLOCK_STYLES.include?(cell.style.to_s) &&
            children.any? { |c| !inline_child?(c) }
          if block_style
            paragraph_inlines = []
            children.each_with_index do |child, index|
              if inline_child?(child)
                paragraph_inlines << child
              else
                unless paragraph_inlines.empty?
                  append(td, "p",
                         paragraph(cell, "#{path}/p", authored: false,
                                                     children: paragraph_inlines))
                  paragraph_inlines = []
                end
                block(td, child, "#{path}/#{index}")
              end
            end
            unless paragraph_inlines.empty?
              append(td, "p",
                     paragraph(cell, "#{path}/p", authored: false,
                                                 children: paragraph_inlines))
            end
          elsif header
            inline_content(td, cell, path)
          else
            append(td, "p",
                   paragraph(cell, "#{path}/p", authored: false))
          end
        end

        # A note keeps the shared NoteBlock; the other AsciiDoc annotation
        # kinds (warning, caution, tip, ...) are admonition blocks.
        def note_block(parent, node, path)
          type = node.annotation_type.to_s.downcase
          return super if type == "note"

          type = "editorial" if type == "editor"
          inlines, blocks = Array(node.children).partition do |child|
            inline_child?(child)
          end
          unless parent.class.attributes.key?(:admonition) ||
              parent.class.attributes.key?(:admonitions)
            unless inlines.empty?
              append(parent, "p",
                     paragraph(node, "#{path}/p", authored: false,
                                                   children: inlines))
            end
            blocks.each_with_index do |child, index|
              block(parent, child, "#{path}/blocks/#{index}")
            end
            return
          end

          admonition = C::MultiParagraph::AdmonitionBlock.new(
            id: id(node, path), type: type,
          )
          unless inlines.empty?
            append(admonition, "p",
                   paragraph(node, "#{path}/p", authored: false,
                                                 children: inlines))
          end
          blocks.each_with_index do |child, index|
            block(admonition, child, "#{path}/blocks/#{index}")
          end
          append(parent, "admonition", admonition)
        end

        # ---- boilerplate ---------------------------------------------------

        def add_boilerplate(root)
          return unless root.class.attributes.key?(:boilerplate)

          path = boilerplate_path
          return unless path

          rendered = ::Liquid::Template.parse(
            File.read(path, encoding: "UTF-8"),
          ).render(boilerplate_template_vars(root))
          root.boilerplate = with_smartquotes_disabled do
            boilerplate_model(rendered)
          end
        end

        # The flavor's boilerplate authority file (`:boilerplate-authority:`,
        # injected from the flavor configuration's copyright notice) wins
        # over the flavor's built-in template.
        def boilerplate_path
          authority = @node&.attr("boilerplate-authority").to_s
          unless authority.empty?
            path = File.expand_path(authority, @node&.attr("docdir").to_s)
            return path if File.file?(path)
          end
          path = File.expand_path("../boilerplate.adoc", __dir__)
          File.file?(path) ? path : nil
        end

        def boilerplate_template_vars(root)
          bibdata = root.bibdata
          publisher = Array(bibdata&.contributor).find do |c|
            Array(c.role).any? { |r| r.type.to_s == "publisher" }
          end
          {
            "publisher" => publisher&.organization&.name&.first&.content.to_s,
            "docyear" => Array(bibdata&.copyright).first&.from.to_s,
            "unpublished" => unpublished?(bibdata),
            "blank" => "",
          }
        end

        def unpublished?(bibdata)
          stage = bibdata&.status&.stage&.content.to_s
          stages = Array(Metanorma::Ribose.configuration.published_stages)
          stages = ["published"] if stages.empty?
          !stages.any? { |s| s.to_s.casecmp(stage).zero? }
        end

        def boilerplate_model(rendered)
          core = ::Metanorma::Document::Builder::Source.parse(
            rendered, format: :asciidoc, resolve_includes: false,
          )
          boilerplate = ::Metanorma::Standoc::Document::Boilerplate.new
          Array(core.children).each_with_index do |node, index|
            next unless node.is_a?(CORE::SectionElement)

            element = node.title.to_s.strip
            attr_name = element.tr("-", "_").to_sym
            next unless boilerplate.class.attributes.key?(attr_name)

            statement = boilerplate_statement(node, "document/boilerplate/#{index}")
            if boilerplate_statement_empty?(statement) &&
                element != "license-statement"
              next
            end

            append(boilerplate, element, statement)
          end
          boilerplate
        end

        BOILERPLATE_CONTENT_ATTRIBUTES = %i[
          title paragraphs unordered_lists ordered_lists tables figures
          svgmaps imagemaps columnbreaks formulas examples notes admonitions
          sourcecode_blocks quote_blocks definition_lists toc_blocks
          term_sources sources literal_blocks fmt_footnote_containers
          passthrough subsection
        ].freeze
        private_constant :BOILERPLATE_CONTENT_ATTRIBUTES

        def boilerplate_statement_empty?(statement)
          BOILERPLATE_CONTENT_ATTRIBUTES.all? do |name|
            boilerplate_content_empty?(statement.public_send(name))
          end
        end

        def boilerplate_content_empty?(value)
          case value
          when nil then true
          when Array
            value.all? { |item| boilerplate_content_empty?(item) }
          when String
            value.strip.empty?
          when S::ContentSection
            boilerplate_statement_empty?(value)
          else
            false
          end
        end

        def boilerplate_statement(node, path)
          statement = S::ContentSection.new
          Array(node.children).each_with_index do |child, index|
            if child.is_a?(CORE::SectionElement)
              append(statement, "clause",
                     boilerplate_clause(child, "#{path}/#{index}"))
            elsif child.is_a?(CORE::ParagraphBlock)
              append(statement, "p",
                     boilerplate_paragraph(child, "#{path}/#{index}"))
            else
              block(statement, child, "#{path}/#{index}")
            end
          end
          statement
        end

        def boilerplate_clause(node, path)
          clause = S::ContentSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            obligation: "normative",
          )
          title = node.title.to_s.strip
          title = "" if title == "{blank}"
          clause.title = title_element(title) unless title.empty?
          Array(node.children).each_with_index do |child, index|
            if child.is_a?(CORE::ParagraphBlock)
              append(clause, "p",
                     boilerplate_paragraph(child, "#{path}/#{index}"))
            else
              block(clause, child, "#{path}/#{index}")
            end
          end
          clause
        end

        def boilerplate_paragraph(node, path)
          paragraph = C::Paragraphs::ParagraphBlock.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          inline_content(paragraph, node, path)
          paragraph
        end
      end
    end
  end
end
