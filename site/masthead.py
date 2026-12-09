"""The header every page of nickelos.dev shares: the front page and the
download page (build-pages.py), the guide (build-help.py) and the blog
(build-blog.py).

A release (release.json beside this file, from scripts/release/
nickel-release-site) adds the blog, the forum and a Download button; before
one, there's no download to point at. The copy of the guide that comes with
NickelOS (offline) keeps the guide's own links and no Download button: it's
read on NickelOS.
"""
import json
import os

here = os.path.dirname(os.path.abspath(__file__))
FORUM = "https://forum.nickelos.dev/"

# A download arrow, drawn in the button's text colour.
# GitHub's mark (Octicons' mark-github, MIT), as GitHub asks it be used: to
# link to the project there.
GITHUB = "https://github.com/dresden196/nickelos"
GITHUB_MARK = ('<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path fill="currentColor" '
               'd="M6.766 11.328c-2.063-.25-3.516-1.734-3.516-3.656 0-.781.281-1.625.75-2.188-.203-.515-.172-1.609.063-2.062.625-.078 1.468.25 1.968.703.594-.187 1.219-.281 1.985-.281.765 0 1.39.094 1.953.265.484-.437 1.344-.765 1.969-.687.218.422.25 1.515.046 2.047.5.593.766 1.39.766 2.203 0 1.922-1.453 3.375-3.547 3.64.531.344.89 1.094.89 1.954v1.625c0 .468.391.734.86.547C13.781 14.359 16 11.53 16 8.03 16 3.61 12.406 0 7.984 0 3.563 0 0 3.61 0 8.031a7.88 7.88 0 0 0 5.172 7.422c.422.156.828-.125.828-.547v-1.25c-.219.094-.5.156-.75.156-1.031 0-1.64-.562-2.078-1.609-.172-.422-.36-.672-.719-.719-.187-.015-.25-.093-.25-.187 0-.188.313-.328.625-.328.453 0 .844.281 1.25.86.313.452.64.655 1.031.655s.641-.14 1-.5c.266-.265.47-.5.657-.656"/></svg>')

# Discord's mark (Simple Icons, CC0), linking to the NickelOS server the
# way Discord's brand guidelines allow.
DISCORD = "https://discord.gg/2U6USyVJPX"
DISCORD_MARK = ('<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path fill="currentColor" '
                'd="M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z"/></svg>')

ARROW = ('<svg viewBox="0 0 16 16" aria-hidden="true" focusable="false">'
         '<path d="M8 2v8m0 0-3.5-3.5M8 10l3.5-3.5M3 13.5h10" fill="none" '
         'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" '
         'stroke-linejoin="round"/></svg>')


def release():
    path = os.path.join(here, "release.json")
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def masthead(current="", offline=False):
    """The <header>. `current` is the label of the page's own link."""
    rel = release() is not None and not offline
    if offline:
        links = [("Guide", "/help/"), ("Troubleshooting", "/help/troubleshooting/"),
                 ("Get help", "/help/community/")]
    else:
        links = [("Features", "/#what"), ("Guide", "/help/")]
        if rel:
            links += [("Blog", "/blog/"), ("Forum", FORUM)]
    nav = "\n".join(
        '      <a href="%s"%s>%s</a>' % (href, ' aria-current="page"' if label == current else "", label)
        for label, href in links)
    button = ""
    if not offline:
        # The project on GitHub and its Discord, left of the Download button.
        button = ('\n      <a class="masthead-icon" href="%s" aria-label="NickelOS on GitHub" '
                  'title="NickelOS on GitHub">%s</a>' % (GITHUB, GITHUB_MARK))
        button += ('\n      <a class="masthead-icon" href="%s" aria-label="NickelOS on Discord" '
                   'title="NickelOS on Discord">%s</a>' % (DISCORD, DISCORD_MARK))
    if rel:
        here_attr = ' aria-current="page"' if current == "Download" else ""
        button += ('\n      <a class="masthead-download" href="/download/"%s>%s<span>Download</span></a>'
                   % (here_attr, ARROW))
    if button:
        button = '\n    <div class="masthead-actions">%s\n    </div>' % button
    return """<header class="masthead">
  <div class="wrap masthead-row">
    <a class="brand" href="/" aria-label="NickelOS home">
      <img src="/assets/img/nickelos-logo-v3.png" alt="" width="32" height="32">
      <span>NickelOS</span>
    </a>
    <nav aria-label="Site">
%s
    </nav>%s
  </div>
</header>""" % (nav, button)
