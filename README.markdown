# cek.io

Source for [cek.io](https://cek.io/), built with [Jekyll 4](https://jekyllrb.com/).

The site was originally an Octopress 2 blog. This branch rebuilds the same site
on Jekyll 4 with the same look, URLs, pagination, archives and category pages.
GitHub Actions builds it and publishes it to GitHub Pages on every push to `source`.

## Layout

| Path | What it is |
|---|---|
| `source/_posts/` | Blog posts (Markdown) |
| `source/_layouts/`, `source/_includes/` | Page templates (the original Octopress theme) |
| `source/stylesheets/screen.css` | Site styles. This is the compiled CSS from the old Sass theme; edit it directly. |
| `source/index.html` | Home page, including the "Hey there" bio |
| `source/_includes/custom/footer.html` | Footer |
| `source/resume.html` | Résumé page (plain HTML) |
| `plugins/octopress.rb` | Octopress compatibility: Markdown engine, code blocks, tags, filters, category pages |
| `_config.yml` | Site settings |

## Setup (once)

Requires Ruby 3.x (tested with 3.4) and Bundler.

    bundle config set --local path vendor/bundle
    bundle install

## Write a post

    bundle exec rake 'new_post[My new post]'

This creates `source/_posts/YYYY-MM-DD-my-new-post.markdown`:

    ---
    layout: post
    title: "My new post"
    date: 2027-01-15 09:00:00 -0500
    comments: true
    categories: ["JavaScript", "Testing"]
    ---
    First paragraph (shown on the home page)...

    <!-- more -->

    The rest of the post...

The URL comes from the date and file name: `/blog/2027/01/15/my-new-post/`.
Categories each get a page and feed under `/blog/categories/`. Code blocks use
` ``` lang ` fences, as before. Posts dated in the future are skipped until that date.

## Preview

    bundle exec rake preview

Then open http://127.0.0.1:4000/. It rebuilds as you edit. (`rake build` builds
once into `public/`, which is not committed.)

## Publish

Push the `source` branch. GitHub Actions (`.github/workflows/pages.yml`) builds
the site and publishes it to cek.io, usually within a couple of minutes; progress
is on the repo's Actions tab. If the build fails, nothing is published and the
previous version stays up.

Pushes to other branches are built but not published, which is a safe way to
try a bigger change.

To undo a change, `git revert` the commit on `source` and push.

Setup this relies on (GitHub repo settings): Pages -> Source = "GitHub Actions",
custom domain `cek.io`, and `source` as the default branch.

## Notes on the migration from Octopress

- **Markdown** is still RDiscount (Octopress's engine), with small adjustments in
  `plugins/octopress.rb` so its output matches the old RDiscount 2.0 (dashes,
  footnotes, standalone `<br>` lines).
- **Syntax highlighting** uses Rouge instead of Pygments (no Python needed). It uses
  the same CSS classes; a few tokens (e.g. method names) are colored slightly differently.
- **Styles**: Sass/Compass are gone; `screen.css` is the final compiled stylesheet.
- **Timezone** is `Europe/London`, matching the 2019 build, so post URLs don't change.
- `source/sitemap.xml` reproduces the old sitemap (Octopress's sitemap plugin is gone).
- Feed and sitemap dates are the newest post's date, not the build time, so
  publishing only changes files whose content changed.
