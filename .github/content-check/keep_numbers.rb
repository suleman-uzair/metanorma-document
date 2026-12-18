# Test only: keep the document's own numbers, to separate renumbering from real loss.
require "metanorma/html"
require "metanorma/html/label_profile"
Metanorma::Html::LabelProfile.define_singleton_method(:kaleidl?) { |_| false }
