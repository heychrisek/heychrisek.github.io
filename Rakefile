# Tasks for building and publishing cek.io.
#
#   bundle exec rake build                 # build the site into public/
#   bundle exec rake preview               # serve it at http://127.0.0.1:4000/
#   bundle exec rake 'new_post[Post title]'
#
# Publishing is done by GitHub Actions (.github/workflows/pages.yml): pushing
# the `source` branch builds the site and publishes it to cek.io.

require "fileutils"
require "time"

ROOT        = __dir__
PUBLIC_DIR  = File.join(ROOT, "public")
POSTS_DIR   = File.join(ROOT, "source", "_posts")
CACHE_DIR   = File.join(ROOT, "source", ".jekyll-cache")

def run(*cmd, dir: ROOT)
  puts "$ #{cmd.join(' ')}"
  system(*cmd, chdir: dir) || abort("Command failed: #{cmd.join(' ')}")
end

desc "Build the site into public/ (from scratch)"
task :build do
  FileUtils.rm_rf([PUBLIC_DIR, CACHE_DIR])
  run "bundle", "exec", "jekyll", "build"
end

desc "Serve the site locally at http://127.0.0.1:4000/ with live rebuilds"
task :preview do
  FileUtils.rm_rf(CACHE_DIR)
  run "bundle", "exec", "jekyll", "serve"
end

desc "Create a new post: rake 'new_post[Post title]'"
task :new_post, [:title] do |_, args|
  title = args[:title].to_s.strip
  abort "Usage: bundle exec rake 'new_post[Post title]'" if title.empty?
  slug = title.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
  now  = Time.now
  path = File.join(POSTS_DIR, "#{now.strftime('%Y-%m-%d')}-#{slug}.markdown")
  abort "Already exists: #{path}" if File.exist?(path)
  File.write(path, <<~POST)
    ---
    layout: post
    title: #{title.inspect}
    date: #{now.strftime('%Y-%m-%d %H:%M:%S %z')}
    comments: true
    categories: []
    ---
    First paragraph (shown on the home page)...

    <!-- more -->

    The rest of the post...
  POST
  puts "Created #{path}"
end
