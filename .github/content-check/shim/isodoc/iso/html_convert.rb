# metanorma-cie still requires this file; metanorma-iso main removed it and
# numbers cross-references with WordConvert instead.
require "isodoc/iso/word_convert"
IsoDoc::Iso::HtmlConvert = IsoDoc::Iso::WordConvert
