# ruby run.rb FLAVOR SAMPLEDIR OUTDIR [--smoke]
# Writes one JSON line per document to OUTDIR/results.jsonl, as each finishes.
require "json"
require "fileutils"

HERE = __dir__
ROOT = File.expand_path("../..", HERE)
ENGINE = File.join(ROOT, "engine")
BASELINE = File.join(ROOT, "engine-before")
DOC_TIMEOUT = Integer(ENV.fetch("DOC_TIMEOUT", "900"))
# Counted from the job's start, so setup is included and the results still get uploaded.
DEADLINE = Integer(ENV.fetch("JOB_START", Time.now.to_i.to_s)) + Integer(ENV.fetch("BUDGET_SECONDS", "18000"))

flavor, samples, outdir, smoke = ARGV
samples = File.expand_path(samples)
outdir = File.expand_path(outdir)
FileUtils.mkdir_p(File.join(outdir, "work"))
config = JSON.parse(File.read(File.join(HERE, "flavors.json")))["checked"].find { |f| f["flavor"] == flavor } or abort("unknown flavor #{flavor}")
base = config["base"]
type = config["taste"] || base

# Every document: the build manifest's entries plus every file that declares itself one.
def documents(root, taste)
  listed = []
  Dir[File.join(root, "**/{metanorma,collection}*.yml")].each do |yml|
    text = File.read(yml, encoding: "utf-8").scrub
    text.scan(/(?:^|[\s-])(?:fileref:\s*)?["']?([\w.\/-]+\.adoc)\b/).flatten.each do |ref|
      path = [File.expand_path(ref, root), File.expand_path(ref, File.dirname(yml))].find { |p| File.exist?(p) }
      listed << (path || File.expand_path(ref, File.dirname(yml)))
    end
  end
  head = ->(f) { File.exist?(f) ? File.foreach(f, encoding: "utf-8").first(80).join.scrub : "" }
  declared = Dir[File.join(root, "**/*.adoc")].reject do |f|
    f.delete_prefix(root).match?(%r{/(sections?|vendor|node_modules|_site)/}) || File.basename(f).match?(/\AREADME/i)
  end
  declared.select! { |f| head.(f).match?(/^:(mn-document-class|docnumber|doctype):/) || File.basename(f).start_with?("document") }
  list = (listed + declared).uniq.sort
  return list unless taste

  list.select { |f| head.(f).match?(/^:mn-document-class:\s*#{Regexp.escape(taste)}\s*$/) }
end

# Runs one stage in its own process group, so a hang or crash costs only that stage.
def stage(bundle, args, dir: ROOT, env: {})
  log = File.join(Dir.pwd, "stage.log")
  env = { "BUNDLE_GEMFILE" => File.join(HERE, bundle, "Gemfile"), "ENGINE" => ENGINE, "LANG" => "C.UTF-8", "LC_ALL" => "C.UTF-8" }.merge(env)
  pid = Process.spawn(env, "bundle", "exec", "ruby", *args, chdir: dir, pgroup: true, out: log, err: %i[child out])
  limit = [DOC_TIMEOUT, DEADLINE - Time.now.to_i].min
  deadline = Time.now + limit
  until (done = Process.waitpid2(pid, Process::WNOHANG))
    if Time.now > deadline
      Process.kill("KILL", -pid)
      Process.waitpid(pid)
      return [false, "timed out after #{limit}s"]
    end
    sleep 1
  end
  text = File.read(log).scrub
  [done[1].success?, text.lines.grep(/error|Error/).first(3).join.then { |e| e.empty? ? text.lines.last(3).join : e }[0, 600]]
end

docs = documents(samples, config["taste"])
if ENV["SHARD"] # "2/3": every third document, starting at the second
  part, parts = ENV["SHARD"].split("/").map { |x| Integer(x) }
  docs = docs.each_with_index.select { |_, i| i % parts == part - 1 }.map(&:first)
end
docs = docs.first(1) if smoke
docs = docs.first(Integer(ENV["MAX_DOCS"])) if ENV["MAX_DOCS"] # local trial runs
results = File.join(outdir, "results.jsonl")
File.write(results, "")
File.write(File.join(outdir, "documents.json"), JSON.generate(docs.map { |d| d.delete_prefix("#{samples}/") }))
preferred = %w[legacy30 legacy25]
Dir.chdir(File.join(outdir, "work")) do
  docs.each_with_index do |adoc, i|
    r = { "flavor" => flavor, "doc" => adoc.delete_prefix("#{samples}/") }
    if !File.exist?(adoc)
      r.merge!("status" => "source-failed", "error" => "listed in a build manifest but the file is missing")
    elsif Time.now.to_i >= DEADLINE
      r["status"] = "not-run-time-budget"
    else
      xml, legacy, after, before = %W[#{i}.xml #{i}.legacy.html #{i}.after.html #{i}.before.html].map { |f| File.expand_path(f) }
      ok, err = stage("new", [File.join(HERE, "compile.rb"), adoc, type, xml])
      if !ok || !File.exist?(xml)
        r.merge!("status" => "source-failed", "error" => err)
      else
        errors = []
        used = preferred.find do |bundle|
          ok, err = stage(bundle, [File.join(HERE, "render.rb"), "legacy", base, xml, legacy], dir: ENGINE)
          errors << "#{bundle}: #{err}" unless ok
          ok
        end
        if !used
          r.merge!("status" => "legacy-failed", "error" => errors.join(" | ")[0, 900])
        else
          r["legacy"] = used
          preferred = preferred.partition { |b| b == used }.flatten # try it first next time
          { "after" => [after, {}], "kept" => [File.expand_path("#{i}.kept.html"), { "KEEP_NUMBERS" => "1" }], "before" => [before, { "ENGINE_LIB" => File.join(BASELINE, "lib") }] }.each do |side, (html, env)|
            ok, err = stage("new", [File.join(HERE, "render.rb"), "new", base, xml, html], dir: ENGINE, env: env)
            if ok
              ok, err = stage("new", [File.join(HERE, "compare.rb"), legacy, html])
              if ok
                data = JSON.parse(File.readlines("stage.log").reverse.find { |l| l.start_with?("{") })
                r["legacy_blocks"] = data.delete("legacy_blocks")
                r[side] = data
              end
            end
            r["#{side}_error"] = err unless ok
          end
          r["status"] = if r["before"] && r["after"] then "compared"
                        elsif r["after"] then "before-failed"
                        elsif r["before"] then "after-failed"
                        else "new-failed"
                        end
        end
      end
    end
    File.open(results, "a") { |f| f.puts(JSON.generate(r)) }
    puts "#{i + 1}/#{docs.size} #{r['doc']}: #{r['status']} before=#{r.dig('before', 'blocks')&.size || '-'} after=#{r.dig('after', 'blocks')&.size || '-'} content-lost=#{r.dig('kept', 'blocks')&.size || '-'} reordered=#{r.dig('kept', 'reordered')&.size || '-'}"
    $stdout.flush
    FileUtils.rm_f(Dir["*.{xml,html}"]) unless ENV["KEEP_HTML"]
  end
end
if smoke
  row = JSON.parse(File.readlines(results).first || "{}")
  abort("smoke test failed: #{JSON.generate(row)[0, 1500]}") unless row["status"] == "compared" && row["before"]
end
