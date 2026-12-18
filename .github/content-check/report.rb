# ruby report.rb RESULTSDIR OUTDIR : merges every flavor into report.md and lost-content.csv
require "json"
require "csv"
require "fileutils"

dir, out = ARGV
FileUtils.mkdir_p(out)
config = JSON.parse(File.read(File.join(__dir__, "flavors.json")))
table = ["| Flavor | Documents | Compared | Not compared | Lost before | Lost after | Fixed | Still lost | Newly lost | Content lost (numbers kept, order ignored) |",
         "|---|---|---|---|---|---|---|---|---|---|"]
skipped = []
rows = [%w[flavor document kind status count tag text]]

config["checked"].each do |f|
  name = f["flavor"]
  listed = Dir[File.join(dir, "**", "content-#{name}", "documents.json")]
  expected = f.fetch("shards", 1)
  if listed.size < expected
    table << "| #{name} | #{listed.empty? ? 'NOT RUN' : "INCOMPLETE: #{listed.size} of #{expected} parts"} | | | | | | | | |"
    skipped << "- #{name}: #{expected - listed.size} of #{expected} parts did not report"
    next if listed.empty?
  end
  docs = listed.flat_map { |l| JSON.parse(File.read(l)) }.uniq
  results = listed.flat_map { |l| File.readlines(File.join(File.dirname(l), "results.jsonl")).map { |x| JSON.parse(x) } }
  (docs - results.map { |r| r["doc"] }).each { |d| skipped << "- #{name} `#{d}`: not run (job stopped)" }
  results.reject { |r| r["status"] == "compared" }.each do |r|
    why = r["error"] || r["after_error"] || r["before_error"]
    skipped << "- #{name} `#{r['doc']}`: #{r['status']}: #{why.to_s.gsub(/\s+/, ' ')[0, 200]}"
  end
  skipped << "- #{name}: no documents found" if docs.empty?
  compared = results.select { |r| r["status"] == "compared" }
  totals = Hash.new(0)
  results.each do |r|
    next unless r["before"] || r["after"]

    both = r["before"] && r["after"]
    %w[blocks links kinds].each do |kind|
      was = r["before"] && r["before"][kind].to_h { |x| [kind == "kinds" ? x[0] : x[1], x] }
      now = r["after"] && r["after"][kind].to_h { |x| [kind == "kinds" ? x[0] : x[1], x] }
      ((was || {}).keys | (now || {}).keys).each do |k|
        tag, text = (now && now[k]) || was[k]
        b = was ? was.fetch(k, [nil, nil, 0])[2] : nil
        a = now ? now.fetch(k, [nil, nil, 0])[2] : nil
        parts = if both
                  { "fixed" => [b - a, 0].max, "still lost" => [a, b].min, "newly lost" => [a - b, 0].max }
                else
                  { (now ? "lost after, before not compared" : "lost before, after not compared") => a || b }
                end
        parts.each { |status, n| rows << [name, r["doc"], kind, status, n, tag, text] if n.positive? }
        next unless kind == "blocks" && both

        totals["before"] += b
        totals["after"] += a
        parts.each { |status, n| totals[status] += n }
      end
    end
  end
  real = compared.sum { |r| r["kept"] ? r["kept"]["blocks"].sum { |x| x[2] } : 0 }
  missed = compared.count { |r| !r["kept"] }
  real = "#{real} (#{missed} not measured)" if missed.positive?
  cells = compared.empty? ? Array.new(6, "-") : [totals["before"], totals["after"], totals["fixed"], totals["still lost"], totals["newly lost"], real]
  table << "| #{name} | #{docs.size} | #{compared.size} | #{docs.size - compared.size} | #{cells.join(' | ')} |"
end
merged = File.readlines(File.join(__dir__, "fixes.txt")).grep_v(/\A\s*(#|\z)/).map do |line|
  repo, base, *prs = line.split
  "- #{repo} `#{base == '-' ? ENV['AFTER_REF'] : base}` + #{prs.map { |p| n, sha = p.split('='); "##{n} `#{sha[0, 8]}`" }.join(', ')}"
end
config["not_checked"].each { |name, why| table << "| #{name} | NOT CHECKED: #{why} | | | | | | | | |" }

File.write(File.join(out, "lost-content.csv"), rows.map(&:to_csv).join)
File.write(File.join(out, "report.md"), <<~MD)
  # Content check: new HTML against legacy HTML

  Before: engine `#{ENV['BEFORE_REF']}`. After: engine `#{ENV['AFTER_REF']}`. Same gems, documents and legacy output on both sides.
  The after side also carries metanorma-document#398 and lutaml#1668. metanorma#1751 (collection rendering) is not tested here.
  A block whose text is all present in a different order is not counted as lost. The last column is the content loss: the other columns also count blocks that only got a new number.
  A document that is not compared has **not** passed. Compared means both sides rendered. Counts are text blocks, one per occurrence; lost counts are a lower bound, as a short block repeated inside a longer one counts as present; `lost-content.csv` also lists lost link texts.
  Its `kinds` rows are hints only: they count class names, and the two engines name some differently (footnote bodies show as lost although their text is there).

  #{table.join("\n")}

  ## Merged into the after side

  #{merged.join("\n")}

  ## Not compared

  #{skipped.empty? ? 'None.' : skipped.join("\n")}
MD
