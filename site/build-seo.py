#!/usr/bin/env python3
# What search engines read (build.sh, last): sitemap.xml, every page the
# build made (the front page, download, the guide, the blog as built here),
# and robots.txt, which lets everything be crawled and names the sitemap and
# the blog's feed. Search engines take a feed as a sitemap too, so a post the
# blog editor publishes is found without a deploy of the site.
import os

SITE = "https://nickelos.dev"
here = os.path.dirname(os.path.abspath(__file__))
skip = {"blog-src", "help-src", "assets", "__pycache__"}

urls = []
for root, dirs, files in os.walk(here):
    dirs[:] = sorted(d for d in dirs if d not in skip and not d.startswith("."))
    if "index.html" in files:
        rel = os.path.relpath(root, here)
        urls.append("/" if rel == "." else "/%s/" % rel.replace(os.sep, "/"))
urls.sort(key=lambda u: (u.count("/"), u))

with open(os.path.join(here, "sitemap.xml"), "w") as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n'
            '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
    for u in urls:
        f.write("  <url><loc>%s%s</loc></url>\n" % (SITE, u))
    f.write("</urlset>\n")
with open(os.path.join(here, "robots.txt"), "w") as f:
    f.write("User-agent: *\nAllow: /\n\nSitemap: %s/sitemap.xml\nSitemap: %s/blog/feed.xml\n" % (SITE, SITE))
print("sitemap: %d pages; robots.txt" % len(urls))
