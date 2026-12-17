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

legacy = ContentParity.content_body(File.read(ARGV[0]))
fresh = ContentParity.content_body(File.read(ARGV[1]))
new_flat = ContentParity.normalize(ContentParity.inline_text_without_popups(fresh))
blocks = ContentParity.text_blocks(legacy)
missing = blocks.group_by { |b| ContentParity.normalize(b["text"]) }.filter_map do |needle, same|
  found = new_flat.include?(needle)
  next if found && same.size == 1

  lost = same.size - (found ? occurrences(new_flat, needle) : 0)
  [same[0]["tag"], same[0]["text"], lost] if lost.positive?
end
r = ContentParity.compare(File.read(ARGV[0]), File.read(ARGV[1]))
puts JSON.generate(
  "legacy_blocks" => blocks.size,
  "blocks" => missing,
  "links" => r["lost_link_texts"].map { |t, n| ["a", t, n] },
  "kinds" => r["lost_kinds"].map { |k| [k, "legacy #{r['legacy_counts'][k]}, new #{r['new_counts'][k]}", 1] },
)
