#!/usr/bin/env python3
# Tells the search engines that take IndexNow (Bing, Yandex, Seznam, Naver,
# Yep) which pages a deploy changed, so they crawl them again now instead of
# whenever they next come round. Google doesn't take IndexNow; it reads
# sitemap.xml.
#
#   deploy.sh: rsync --itemize-changes ... | indexnow.py   (changed and deleted
#              index.html files are the pages)
#   indexnow.py URL...                                     (these pages)
#   -n: print the pages, send nothing
#
# The key is the name of the 32-hex-digit .txt file at the site's root, which
# holds the key itself: IndexNow fetches it to check a submission is ours.
import glob, json, os, re, sys, urllib.request

SITE = "https://nickelos.dev"
HERE = os.path.dirname(os.path.abspath(__file__))

args = sys.argv[1:]
dry = "-n" in args
args = [a for a in args if a != "-n"]
keys = [os.path.basename(p)[:-4] for p in glob.glob(os.path.join(HERE, "*.txt"))
        if re.fullmatch(r"[0-9a-f]{32}\.txt", os.path.basename(p))]
if len(keys) != 1:
    sys.exit("indexnow: want one key file (32 hex digits).txt in %s, found %d" % (HERE, len(keys)))
key = keys[0]

if args:
    urls = args
else:
    urls = []
    for line in sys.stdin:
        # "<f" is a file sent to the server ("<" over ssh, ">" for a local copy).
        m = re.match(r"(?:[<>]f\S*|\*deleting)\s+((?:.*/)?)index\.html$", line.rstrip("\n"))
        if m:
            urls.append(SITE + "/" + m.group(1))
if not urls:
    print("indexnow: no pages changed")
    sys.exit(0)
for u in urls:
    print("indexnow: " + u)
if dry:
    sys.exit(0)
body = json.dumps({"host": SITE.split("//")[1], "key": key,
                   "keyLocation": "%s/%s.txt" % (SITE, key), "urlList": urls}).encode()
req = urllib.request.Request("https://api.indexnow.org/indexnow", data=body,
                             headers={"Content-Type": "application/json; charset=utf-8"})
try:
    with urllib.request.urlopen(req, timeout=20) as r:
        print("indexnow: %d page(s) sent (HTTP %d)" % (len(urls), r.status))
except Exception as e:
    # The site is already deployed; a missed ping only means waiting for a crawl.
    print("indexnow: not sent: %s" % e, file=sys.stderr)
