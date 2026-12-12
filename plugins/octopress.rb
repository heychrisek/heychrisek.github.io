# Octopress 2 compatibility for Jekyll 4.
#
# Ports the parts of Octopress's plugins that this site's templates and posts
# actually use, so the generated site matches what Octopress produced:
#
#   * RDiscount Markdown converter (Octopress's engine), selected in _config.yml
#   * content filters: ``` code blocks before rendering; RubyPants after
#   * Liquid filters used by the templates (excerpt, titlecase, expand_urls, ...)
#   * ordinal dates ("Jun 27th, 2019") as post.date_formatted
#   * tags used by posts: img, imgcap, blockquote, include_code, codeblock
#   * include_array tag used by the layouts for sidebar asides
#   * category index pages + per-category Atom feeds under blog/categories/
#
# Syntax highlighting uses Rouge (built into Jekyll) instead of Pygments; it
# emits the same CSS class names, so the existing stylesheet still applies.

require "time"
require "cgi"
require "pathname"
require "rdiscount"
require "rouge"
require "stringex"
Stringex::Localization.backend = :internal # no Rails i18n locales here
require_relative "rubypants"
require_relative "titlecase"

# ---------------------------------------------------------------------------
# Markdown: RDiscount (markdown: RDiscountParser in _config.yml)
# ---------------------------------------------------------------------------
module Jekyll
  module Converters
    class Markdown
      class RDiscountParser
        def initialize(config)
          @extensions = Array(config.dig("rdiscount", "extensions")).map(&:to_sym)
        end

        def convert(content)
          html = RDiscount.new(mark_spaced_hyphens(content), *@extensions).to_html
          match_rdiscount_2_0(html)
        end

        private

        # Octopress used RDiscount 2.0.7; current RDiscount differs in a few
        # small ways. These adjustments make the output match the old site.

        EN_DASH_MARK = "" # private-use placeholder, replaced after conversion
        BLOCK_TAGS = %w[address article aside blockquote center div dl fieldset figure footer
                        form h1 h2 h3 h4 h5 h6 header hr iframe li nav noscript ol p pre
                        script section style table tbody td tfoot th thead tr ul].freeze
        BLOCK_START = /\A<(#{BLOCK_TAGS.join('|')})\b/i

        # RDiscount 2.0 turned a spaced hyphen ("a - b") into an en dash, but only
        # in Markdown text: not in raw HTML blocks, indented code or `code spans`.
        def mark_spaced_hyphens(markdown)
          lines = markdown.lines
          out = []
          i = 0
          while i < lines.size
            line = lines[i]
            if (m = line.match(BLOCK_START))
              # Raw HTML block: runs until its tag is closed. A tag that is never
              # closed (e.g. <hr>) is a block of just that line.
              last = raw_block_end(lines, i, m[1].downcase)
              out.concat(lines[i..last])
              i = last + 1
              next
            end
            out << if line.match?(/\A( {4}|\t)/)
                     line
                   else
                     # " - " and " ->" outside `code spans`
                     line.gsub(/(`+)[^`]*?\1|(?<=\S) -(?=[ >])/) do |match|
                       match.start_with?("`") ? match : " #{EN_DASH_MARK}"
                     end
                   end
            i += 1
          end
          out.join
        end

        def raw_block_end(lines, start, tag)
          depth = 0
          (start...lines.size).each do |j|
            depth += lines[j].scan(/<#{tag}\b/i).size - lines[j].scan(%r{</#{tag}>}i).size
            return j if depth <= 0
          end
          start
        end

        def match_rdiscount_2_0(html)
          # "--" was an em dash (now an en dash, with "---" for em). Posts never
          # type &ndash; themselves, so every &ndash; here came from "--".
          html = html.gsub("&ndash;", "&mdash;").gsub(EN_DASH_MARK, "&ndash;")
          # Footnote text was wrapped in a paragraph.
          html = html.gsub(%r{<li id="fn:(\d+)">\s*(?!<p>)(.*?)\s*</li>}m) do
            %(<li id="fn:#{Regexp.last_match(1)}"><p>#{Regexp.last_match(2)}</p></li>)
          end
          # A line holding only <br> was its own block, outside any paragraph.
          html.gsub("<p><br></p>", "<br>")
              .gsub("\n<br></p>", "</p>\n\n<br>")
              .gsub("<p><br>\n", "<br>\n<p>")
        end
      end
    end
  end
end

# ---------------------------------------------------------------------------
# Code highlighting (Octopress's tableized, line-numbered code figures)
# ---------------------------------------------------------------------------
module TemplateWrapper
  # Wraps HTML so the Markdown converter leaves it alone; removed after conversion.
  def safe_wrap(input)
    "<div class='bogus-wrapper'><notextile>#{input}</notextile></div>"
  end

  def unwrap(input)
    input.gsub(%r{<div class='bogus-wrapper'><notextile>(.+?)</notextile></div>}m) { Regexp.last_match(1) }
  end
end

module HighlightCode
  LANG_ALIASES = { "ru" => "ruby", "m" => "objc", "pl" => "perl", "yml" => "yaml" }.freeze

  def highlight(str, lang)
    lang = LANG_ALIASES.fetch(lang, lang)
    str = pygments(str, lang).match(%r{<pre>(.+)</pre>}m)[1].to_s.gsub(/ *$/, "")
    tableize_code(str, lang)
  end

  # Same shape as Pygments' HTML output, produced with Rouge.
  def pygments(code, lang)
    # Pygments defaults: strip leading/trailing newlines, then end with exactly one.
    code = code.gsub(/\A\n+|\n+\z/, "") + "\n"
    # With no language given, Pygments guessed one (e.g. from a #! line); so does Rouge.
    lexer = lang.to_s.empty? ? Rouge::Lexer.guess(source: code) : Rouge::Lexer.find_fancy(lang, code)
    lexer ||= Rouge::Lexers::PlainText.new
    lexer = Rouge::Lexers::PHP.new(start_inline: true) if lexer.tag == "php"
    # Like Pygments, never let a token's <span> cross a line break: Octopress wraps
    # each line of code in its own element, so spans must open and close per line.
    formatter = Rouge::Formatters::HTML.new
    html = +""
    lexer.lex(code).each do |token, value|
      value.split(/(\n)/).each do |part|
        next if part.empty?

        html << (part == "\n" ? "\n" : formatter.span(token, part))
      end
    end
    %(<div class="highlight"><pre>#{html}</pre></div>)
  end

  def tableize_code(str, lang = "")
    table = '<div class="highlight"><table><tr><td class="gutter"><pre class="line-numbers">'
    code = +""
    str.lines.each_with_index do |line, index|
      table += "<span class='line-number'>#{index + 1}</span>\n"
      code  += "<span class='line'>#{line}</span>"
    end
    table + "</pre></td><td class='code'><pre><code class='#{lang}'>#{code}</code></pre></td></tr></table></div>"
  end
end

module BacktickCodeBlock
  include HighlightCode

  ALL_OPTIONS  = %r{([^\s]+)\s+(.+?)\s+(https?://\S+|/\S+)\s*(.+)?}i
  LANG_CAPTION = /([^\s]+)\s*(.+)?/i

  def render_code_block(input)
    input.gsub(/^`{3} *([^\n]+)?\n(.+?)\n`{3}/m) do
      options = Regexp.last_match(1) || ""
      str = Regexp.last_match(2)
      lang = caption = nil
      if options =~ ALL_OPTIONS
        lang = Regexp.last_match(1)
        caption = "<figcaption><span>#{Regexp.last_match(2)}</span><a href='#{Regexp.last_match(3)}'>#{Regexp.last_match(4) || 'link'}</a></figcaption>"
      elsif options =~ LANG_CAPTION
        lang = Regexp.last_match(1)
        caption = "<figcaption><span>#{Regexp.last_match(2)}</span></figcaption>"
      end
      str = str.gsub(/^( {4}|\t)/, "") if str.match(/\A( {4}|\t)/)
      if lang.nil? || lang == "plain"
        code = tableize_code(str.gsub("<", "&lt;").gsub(">", "&gt;"))
        "<figure class='code'>#{caption}#{code}</figure>"
      elsif lang.include?("-raw")
        "``` #{options.sub('-raw', '')}\n#{str}\n```\n"
      else
        "<figure class='code'>#{caption}#{highlight(str, lang)}</figure>"
      end
    end
  end
end

# ---------------------------------------------------------------------------
# Content filters (Octopress post_filters + octopress_filters)
# ---------------------------------------------------------------------------
module OctopressContentFilters
  extend BacktickCodeBlock
  extend TemplateWrapper

  FILTERABLE = /html|textile|markdown|md|haml|slim|xml/

  def self.filterable?(item)
    # Octopress only filtered plain pages and posts, not generated category pages.
    return false if item.is_a?(CategoryIndex) || item.is_a?(CategoryFeed)

    item.extname.to_s.match?(FILTERABLE)
  end

  def self.pre_filter(input)
    input = render_code_block(input)
    input.gsub(%r{(<figure.+?>.+?</figure>)}m) { safe_wrap(Regexp.last_match(1)) }
  end

  def self.post_filter(input)
    RubyPants.new(unwrap(input)).to_html
  end
end

Jekyll::Hooks.register [:pages, :posts], :pre_render do |item, _payload|
  item.content = OctopressContentFilters.pre_filter(item.content) if OctopressContentFilters.filterable?(item)
end

Jekyll::Hooks.register [:pages, :posts], :post_convert do |item|
  item.content = OctopressContentFilters.post_filter(item.content) if OctopressContentFilters.filterable?(item)
end

# ---------------------------------------------------------------------------
# Dates: post.date_formatted / post.updated_formatted ("Jun 27th, 2019")
# ---------------------------------------------------------------------------
module OctopressDate
  module_function

  def datetime(date)
    date.is_a?(String) ? Time.parse(date) : date
  end

  def ordinal(number)
    if (11..13).cover?(number.to_i % 100)
      "#{number}<span>th</span>"
    else
      case number.to_i % 10
      when 1 then "#{number}<span>st</span>"
      when 2 then "#{number}<span>nd</span>"
      when 3 then "#{number}<span>rd</span>"
      else        "#{number}<span>th</span>"
      end
    end
  end

  def format_date(date, format)
    date = datetime(date)
    if format.nil? || format.empty? || format == "ordinal"
      "#{date.strftime('%b')} #{ordinal(date.strftime('%e').to_i)}, #{date.strftime('%Y')}"
    else
      date.strftime(format).gsub("%o", ordinal(date.strftime("%e").to_i))
    end
  end

  def add_formatted_dates(item)
    format = item.site.config["date_format"]
    item.data["date_formatted"] = format_date(item.data["date"], format) if item.data["date"]
    item.data["updated_formatted"] = format_date(item.data["updated"], format) if item.data["updated"]
  end
end

# After reading, when front matter dates are available.
Jekyll::Hooks.register :site, :post_read do |site|
  (site.posts.docs + site.pages).each { |item| OctopressDate.add_formatted_dates(item) }
end

# ---------------------------------------------------------------------------
# Liquid filters used by the templates
# ---------------------------------------------------------------------------
module OctopressLiquidFilters
  def datetime(date)
    OctopressDate.datetime(date)
  end

  # Blog index: split posts on the <!--more--> marker.
  def excerpt(input)
    input.index(/<!--\s*more\s*-->/i) ? input.split(/<!--\s*more\s*-->/i)[0] : input
  end

  def has_excerpt(input)
    input =~ /<!--\s*more\s*-->/i ? true : false
  end

  def summary(input)
    input.index(/\n\n/) ? input.split(/\n\n/)[0] : input
  end

  # Page description: the entry-content div of a rendered template, if any.
  def raw_content(input)
    match = %r{<div class="entry-content">(?<content>[\s\S]*?)</div>\s*<(footer|/article)>}.match(input)
    match ? match[:content] : input
  end

  def cdata_escape(input)
    input.gsub(/<!\[CDATA\[/, "&lt;![CDATA[").gsub(/\]\]>/, "]]&gt;")
  end

  def expand_urls(input, url = "")
    url ||= "/"
    input.gsub(%r{(\s+(href|src)\s*=\s*["|']{1})(/[^/>]{1}[^"'>]*)}) do
      Regexp.last_match(1) + url + Regexp.last_match(3)
    end
  end

  # Octopress's word-aware truncate with a typographic ellipsis.
  def truncate(input, length)
    if input.length > length && input[0..(length - 1)] =~ /(.+)\b.+$/im
      Regexp.last_match(1).strip + " &hellip;"
    else
      input
    end
  end

  def truncatewords(input, length)
    words = input.split(" ")
    words.length > length ? words[0..length - 1].join(" ").strip + " &hellip;" : input
  end

  def condense_spaces(input)
    input.gsub(/\s{2,}/, " ")
  end

  def strip_slash(input)
    input =~ %r{(.+)/$|^/$} ? Regexp.last_match(1) : input
  end

  def shorthand_url(input)
    input.gsub(%r{(https?://)(\S+)}) { Regexp.last_match(2) }
  end

  def titlecase(input)
    input.titlecase
  end

  def category_links(categories)
    links = categories.sort.map { |c| category_link(c) }
    case links.length
    when 0 then ""
    when 1 then links[0].to_s
    else "#{links[0...-1].join(', ')}, #{links[-1]}"
    end
  end

  def category_link(category)
    dir = @context.registers[:site].config["category_dir"]
    "<a class='category' href='/#{dir}/#{category.to_url}/'>#{category}</a>"
  end
end
Liquid::Template.register_filter(OctopressLiquidFilters)

# ---------------------------------------------------------------------------
# Tags used in posts
# ---------------------------------------------------------------------------
module Octopress
  class ImageTag < Liquid::Tag
    ATTRIBUTES = %w[class src width height title].freeze

    def initialize(tag_name, markup, tokens)
      super
      @img = nil
      if markup =~ %r{(?<class>\S.*\s+)?(?<src>(?:https?://|/|\S+/)\S+)(?:\s+(?<width>\d+))?(?:\s+(?<height>\d+))?(?<title>\s+.+)?}i
        match = Regexp.last_match
        @img = ATTRIBUTES.each_with_object({}) { |attr, img| img[attr] = match[attr].strip if match[attr] }
        if /(?:"|')(?<title>[^"']+)?(?:"|')\s+(?:"|')(?<alt>[^"']+)?(?:"|')/ =~ @img["title"]
          @img["title"] = title
          @img["alt"] = alt
        elsif @img["title"]
          @img["alt"] = @img["title"].gsub!(/"/, "&#34;")
        end
        @img["class"] = @img["class"].delete('"') if @img["class"]
      end
    end

    def render(_context)
      if @img
        "<img #{@img.map { |k, v| "#{k}=\"#{v}\"" if v }.join(' ')}>"
      else
        "Error processing input, expected syntax: {% img [class name(s)] [http[s]:/]/path/to/image [width [height]] [title text | \"title text\" [\"alt text\"]] %}"
      end
    end
  end

  class CaptionImageTag < Liquid::Tag
    def initialize(tag_name, markup, tokens)
      super
      @img = nil
      @title = nil
      @class = ""
      @width = ""
      @height = ""
      if markup =~ %r{(\S.*\s+)?(https?://|/)(\S+)(\s+\d+\s+\d+)?(\s+.+)?}i
        @class = Regexp.last_match(1) || ""
        @img = Regexp.last_match(2) + Regexp.last_match(3)
        @title = Regexp.last_match(5).strip if Regexp.last_match(5)
        if Regexp.last_match(4) =~ /\s*(\d+)\s+(\d+)/
          @width = Regexp.last_match(1)
          @height = Regexp.last_match(2)
        end
      end
    end

    def render(_context)
      if @img
        "<span class='#{('caption-wrapper ' + @class).rstrip}'>" \
          "<img class='caption' src='#{@img}' width='#{@width}' height='#{@height}' title='#{@title}'>" \
          "<span class='caption-text'>#{@title}</span>" \
          "</span>"
      else
        "Error processing input, expected syntax: {% img [class name(s)] /url/to/image [width height] [title text] %}"
      end
    end
  end

  class Blockquote < Liquid::Block
    FULL_CITE_WITH_TITLE = %r{(\S.*)\s+(https?://)(\S+)\s+(.+)}i
    FULL_CITE = %r{(\S.*)\s+(https?://)(\S+)}i
    AUTHOR_TITLE = /([^,]+),([^,]+)/
    AUTHOR = /(.+)/

    def initialize(tag_name, markup, tokens)
      super
      @by = @source = @title = nil
      if markup =~ FULL_CITE_WITH_TITLE
        @by = Regexp.last_match(1)
        @source = Regexp.last_match(2) + Regexp.last_match(3)
        @title = Regexp.last_match(4).titlecase.strip
      elsif markup =~ FULL_CITE
        @by = Regexp.last_match(1)
        @source = Regexp.last_match(2) + Regexp.last_match(3)
      elsif markup =~ AUTHOR_TITLE
        @by = Regexp.last_match(1)
        @title = Regexp.last_match(2).titlecase.strip
      elsif markup =~ AUTHOR
        @by = Regexp.last_match(1)
      end
    end

    def render(context)
      quote = paragraphize(super)
      author = "<strong>#{@by.strip}</strong>" if @by
      if @source
        parts = []
        @source.match(%r{https?://(.+)})[1].split("/").each do |part|
          parts << part if (parts + [part]).join("/").length < 32
        end
        source = parts.join("/")
        source += "/&hellip;" unless source == @source
      end
      cite = if !@source.nil?
               " <cite><a href='#{@source}'>#{@title || source}</a></cite>"
             elsif !@title.nil?
               " <cite>#{@title}</cite>"
             end
      inner = if @by.nil? then quote
              elsif cite then "#{quote}<footer>#{author + cite}</footer>"
              else "#{quote}<footer>#{author}</footer>"
              end
      "<blockquote>#{inner}</blockquote>"
    end

    def paragraphize(input)
      "<p>#{input.strip.gsub(/\n\n/, '</p><p>').gsub(/\n/, '<br/>')}</p>"
    end
  end

  class IncludeCodeTag < Liquid::Tag
    include HighlightCode
    include TemplateWrapper

    def initialize(tag_name, markup, tokens)
      super
      @title = nil
      @file = nil
      @filetype = nil
      if markup.strip =~ /\s*lang:(\S+)/i
        @filetype = Regexp.last_match(1)
        markup = markup.strip.sub(/lang:\S+/i, "")
      end
      if markup.strip =~ %r{(.*)?(\s+|^)(/*\S+)}i
        @title = Regexp.last_match(1)
        @file = Regexp.last_match(3)
      end
    end

    def render(context)
      site = context.registers[:site]
      code_dir = site.config["code_dir"].to_s.sub(%r{^/}, "")
      code_dir = "downloads/code" if code_dir.empty?
      code_path = (Pathname.new(site.source) + code_dir).expand_path
      file = code_path + @file
      return "Code directory '#{code_path}' cannot be a symlink" if File.symlink?(code_path)
      return "File #{file} could not be found" unless file.file?

      code = file.read
      filetype = @filetype || file.extname.sub(".", "")
      # Octopress quirk kept on purpose: an empty title still yields " (file.ext)".
      title = @title ? "#{@title} (#{file.basename})" : file.basename
      url = "/#{code_dir}/#{@file}"
      source = "<figure class='code'><figcaption><span>#{title}</span> <a href='#{url}'>download</a></figcaption>\n"
      source += "#{highlight(code, filetype)}</figure>"
      safe_wrap(source)
    end
  end

  class CodeBlock < Liquid::Block
    include HighlightCode
    include TemplateWrapper

    CAPTION_URL_TITLE = %r{(\S[\S\s]*)\s+(https?://\S+|/\S+)\s*(.+)?}i
    CAPTION = /(\S[\S\s]*)/

    def initialize(tag_name, markup, tokens)
      super
      @caption = nil
      @filetype = nil
      if markup =~ /\s*lang:(\S+)/i
        @filetype = Regexp.last_match(1)
        markup = markup.sub(/\s*lang:(\S+)/i, "")
      end
      if markup =~ CAPTION_URL_TITLE
        @file = Regexp.last_match(1)
        @caption = "<figcaption><span>#{Regexp.last_match(1)}</span><a href='#{Regexp.last_match(2)}'>#{Regexp.last_match(3) || 'link'}</a></figcaption>"
      elsif markup =~ CAPTION
        @file = Regexp.last_match(1)
        @caption = "<figcaption><span>#{Regexp.last_match(1)}</span></figcaption>\n"
      end
      @filetype = Regexp.last_match(1) if @file =~ /\S[\S\s]*\w+\.(\w+)/ && @filetype.nil?
    end

    def render(context)
      code = super
      source = +"<figure class='code'>"
      source << @caption if @caption
      source << if @filetype
                  "#{highlight(code, @filetype)}</figure>"
                else
                  "#{tableize_code(code.strip.gsub(/</, '&lt;'))}</figure>"
                end
      safe_wrap(source)
    end
  end

  # {% highlight lang %}: Jekyll 0.12's plain (uncolored) output, as the old site
  # had it, instead of Jekyll 4's Rouge figure.
  class PlainHighlightBlock < Liquid::Block
    def initialize(tag_name, markup, tokens)
      super
      @lang = markup.strip.split(/\s+/).first
    end

    def render(context)
      code = CGI.escapeHTML(super.to_s).strip
      "<div>\n  <pre><code class='#{@lang}'>#{code}</code></pre>\n</div>\n"
    end
  end

  # Renders each _includes file named in a _config.yml array (sidebar asides).
  class IncludeArrayTag < Liquid::Tag
    def initialize(tag_name, markup, tokens)
      super
      @array_name = markup.strip
    end

    def render(context)
      site = context.registers[:site]
      includes_dir = File.join(site.source, "_includes")
      Array(site.config[@array_name]).map do |file|
        next "Include file '#{file}' contains invalid characters or sequences" if file !~ %r{^[a-zA-Z0-9_/.-]+$} || file =~ %r{\./|/\.}

        path = File.join(includes_dir, file)
        next "Included file '#{file}' not found in _includes directory" unless File.file?(path) && !File.symlink?(path)

        context.stack { Liquid::Template.parse(File.read(path)).render(context) }
      end.join
    end
  end
end

Liquid::Template.register_tag("img", Octopress::ImageTag)
Liquid::Template.register_tag("imgcap", Octopress::CaptionImageTag)
Liquid::Template.register_tag("blockquote", Octopress::Blockquote)
Liquid::Template.register_tag("include_code", Octopress::IncludeCodeTag)
Liquid::Template.register_tag("codeblock", Octopress::CodeBlock)
Liquid::Template.register_tag("include_array", Octopress::IncludeArrayTag)
Liquid::Template.register_tag("highlight", Octopress::PlainHighlightBlock)

# ---------------------------------------------------------------------------
# Category pages: blog/categories/<slug>/index.html and atom.xml
# ---------------------------------------------------------------------------
# Jekyll caches parsed Liquid templates by a shortened path, and shortens any path
# containing "/gems/" as if it were a theme gem: blog/categories/gems/index.html
# would collide with the home page's index.html (and atom.xml with the main feed).
# Reporting the full source path avoids that.
module FullSourcePath
  def path
    File.join(@site.source, relative_path)
  end
end

class CategoryIndex < Jekyll::Page
  include FullSourcePath

  def initialize(site, dir, category)
    @site = site
    @base = site.source
    @dir = dir
    @name = "index.html"
    process(@name)
    read_yaml(File.join(@base, "_layouts"), "category_index.html")
    prefix = site.config["category_title_prefix"] || "Category: "
    data["category"] = category
    data["title"] = "#{prefix}#{category}"
    data["description"] = "#{site.config['category_meta_description_prefix'] || 'Category: '}#{category}"
  end
end

class CategoryFeed < Jekyll::Page
  include FullSourcePath

  def initialize(site, dir, category)
    @site = site
    @base = site.source
    @dir = dir
    @name = "atom.xml"
    process(@name)
    read_yaml(File.join(@base, "_includes/custom"), "category_feed.xml")
    prefix = site.config["category_title_prefix"] || "Category: "
    data["category"] = category
    data["title"] = "#{prefix}#{category}"
    data["description"] = "#{site.config['category_meta_description_prefix'] || 'Category: '}#{category}"
    data["feed_url"] = "#{dir}/#{@name}"
  end
end

class OctopressCategoryGenerator < Jekyll::Generator
  safe true
  priority :low

  def generate(site)
    dir = site.config["category_dir"] || "categories"
    site.categories.each_key do |category|
      path = File.join(dir, category.to_url)
      site.pages << CategoryIndex.new(site, path, category)
      site.pages << CategoryFeed.new(site, path, category)
    end
  end
end
