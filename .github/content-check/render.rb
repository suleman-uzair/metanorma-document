# ruby render.rb legacy|new BASE XML OUTHTML  (inside the matching bundle)
# ENGINE_LIB puts another engine's lib first, so the same gems run older engine code.
mode, base, xml, out = ARGV
$LOAD_PATH.unshift(File.expand_path(ENV["ENGINE_LIB"])) if ENV["ENGINE_LIB"]
require "isodoc"
require_relative "lutaml_1668" if mode == "new" && !ENV["ENGINE_LIB"]
["metanorma-#{base}", "isodoc/#{base}"].each do |lib|
  require lib
rescue LoadError
  nil
end
load File.join(ENV.fetch("ENGINE"), "script/content_parity.rb")
require_relative "keep_numbers" if ENV["KEEP_NUMBERS"]
pres = File.read(xml)
File.write(out, mode == "legacy" ? ContentParity.legacy_html(base, pres) : ContentParity.new_html(base, pres))
if ENV["ENGINE_LIB"]
  current = File.join(File.expand_path(ENV.fetch("ENGINE")), "lib/")
  leaked = $LOADED_FEATURES.grep(/\A#{Regexp.escape(current)}/).reject { |f| f.end_with?("/version.rb") }
  abort("baseline run loaded current engine files: #{leaked.first(3).join(' ')}") unless leaked.empty?
end
