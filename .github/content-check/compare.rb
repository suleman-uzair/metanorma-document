# ruby compare.rb LEGACY_HTML NEW_HTML  -> JSON with every missing block, counted by occurrence
require "json"
load File.join(ENV.fetch("ENGINE"), "script/content_parity.rb")

def occurrences(text, needle)
  count = from = 0
  while (at = text.byteindex(needle, from)) # byte offsets stay fast on non-ASCII text
    count += 1
    from = at + needle.bytesize
  end
  count
end

# A block whose text is all there in a different order, such as a list the new
# engine puts between two sentences of a requirement. It is covered by runs of
# consecutive words, each long enough not to match by chance (20 characters,
# or 12 over several words for a label that ends the block), so one missing word still counts the
# block as lost.

def reordered?(text, haystack)
  words = text.unicode_normalize(:nfkc).split(/[^[:alnum:]]+/).map { |w| ContentParity.normalize(w) }.reject(&:empty?)
  from = 0
  while from < words.size
    run = +""
    at = from
    at += 1 while at < words.size && haystack.include?(run + words[at]) && (run << words[at])
    label = at == words.size && at - from > 1 && run.length >= 12
    return false unless run.length >= 20 || label

    from = at
  end
  true
end

legacy = ContentParity.content_body(File.read(ARGV[0]))
fresh = ContentParity.content_body(File.read(ARGV[1]))
new_flat = ContentParity.normalize(ContentParity.inline_text_without_popups(fresh))
# The legacy converter prints an index title twice in a row, so only one copy
# counts. A heading that the new page drops is still reported.
legacy.css("h1, h2, h3, h4, h5, h6").each do |heading|
  prev = heading.previous_element
  same = prev && prev.name == heading.name && ContentParity.normalize(prev.text) == ContentParity.normalize(heading.text)
  heading.remove if same
end
blocks = ContentParity.text_blocks(legacy)
reordered = []
missing = blocks.group_by { |b| ContentParity.normalize(b["text"]) }.filter_map do |needle, same|
  found = new_flat.include?(needle)
  next if found && same.size == 1

  lost = same.size - (found ? occurrences(new_flat, needle) : 0)
  next unless lost.positive?

  entry = [same[0]["tag"], same[0]["text"], lost]
  next entry if found || !reordered?(same[0]["text"], new_flat)

  reordered << entry
  nil
end
r = ContentParity.compare(File.read(ARGV[0]), File.read(ARGV[1]))
puts JSON.generate(
  "legacy_blocks" => blocks.size,
  "blocks" => missing,
  "reordered" => reordered,
  "links" => r["lost_link_texts"].map { |t, n| ["a", t, n] },
  "kinds" => r["lost_kinds"].map { |k| [k, "legacy #{r['legacy_counts'][k]}, new #{r['new_counts'][k]}", 1] },
)
