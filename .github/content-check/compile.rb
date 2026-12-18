# Inside the new bundle: ruby compile.rb ADOC TYPE OUTXML
require "asciidoctor"
# Samples include files outside the document's folder.
module UnsafeIncludes
  def convert(input, options = {}) = super(input, options.merge(safe: :unsafe))
end
Asciidoctor.singleton_class.prepend(UnsafeIncludes)
require "metanorma"
require "fileutils"

adoc, type, out = ARGV
# The gem's entry file does not register the oiml flavor.
require "metanorma/oiml/document" if type == "oiml"
# Appended, so the stand-in loads only when metanorma-iso has no such file.
$LOAD_PATH.push(File.join(__dir__, "shim")) if type == "cie"
Dir.chdir(File.dirname(adoc)) do
  before = Dir["*.presentation.xml"].to_h { |f| [f, File.mtime(f)] }
  Metanorma::Compile.new.compile(File.basename(adoc), type: type.to_sym, extension_keys: [:presentation],
                                                      agree_to_terms: true, no_install_fonts: true, install_fonts: false)
  own = "#{File.basename(adoc, '.adoc')}.presentation.xml"
  made = Dir["*.presentation.xml"].select { |f| before[f] != File.mtime(f) }
  xml = made.include?(own) ? own : made.first or abort("no presentation XML produced")
  abort("a mandatory include is missing (Unresolved directive)") if File.read(xml, encoding: "utf-8").include?("Unresolved directive")
  FileUtils.cp(xml, out)
end
