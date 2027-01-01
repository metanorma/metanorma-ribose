<?xml version="1.0" encoding="UTF-8"?>
<schema xmlns="http://purl.oclc.org/dsdl/schematron">
  <pattern id="ribose-bibdata">
    <rule context="/*[local-name()='metanorma' and @flavor='ribose' and
                      namespace-uri()='https://www.metanorma.org/ns/standoc']
                   /*[local-name()='bibdata']/*[local-name()='ext']/*[local-name()='doctype']">
      <assert id="ribose.doctype"
              test="normalize-space(.) = 'policy-and-procedures' or
                    normalize-space(.) = 'best-practices' or
                    normalize-space(.) = 'supporting-document' or
                    normalize-space(.) = 'report' or
                    normalize-space(.) = 'legal' or
                    normalize-space(.) = 'directives' or
                    normalize-space(.) = 'proposal' or
                    normalize-space(.) = 'standard'">
        The document type must be a recognized Ribose document type.
      </assert>
    </rule>
  </pattern>
</schema>
