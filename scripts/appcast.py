#
#  appcast.py
#  Encore
#
#  Created by Dhimant Soni on 12/4/26.
#
# Adds a release to Encore's Sparkle feed (appcast.xml), newest first. Called by
# make-dmg.sh; a release with the same build number is replaced.
import argparse
import os
import re
import sys
from email.utils import formatdate
from xml.sax.saxutils import escape

HEAD = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Encore</title>
        <link>https://github.com/dhimantsoni/EncoreForYTMusic</link>
        <description>Encore's releases, newest first.</description>
        <language>en</language>
    </channel>
</rss>
"""

parser = argparse.ArgumentParser()
parser.add_argument("appcast")
parser.add_argument("--build", required=True)
parser.add_argument("--release", required=True)
parser.add_argument("--minimum-system", required=True)
parser.add_argument("--url", required=True)
parser.add_argument("--enclosure", required=True, help='sign_update\'s output: sparkle:edSignature="…" length="…"')
parser.add_argument("--notes")
args = parser.parse_args()

if not re.fullmatch(r'\s*sparkle:edSignature="[A-Za-z0-9+/=]+" length="\d+"\s*', args.enclosure):
    sys.exit("error: unexpected sign_update output")

description = ""
if args.notes and os.path.exists(args.notes):
    notes = open(args.notes, encoding="utf-8").read().strip().replace("]]>", "]]&gt;")
    description = f'\n            <description sparkle:format="markdown"><![CDATA[\n{notes}\n            ]]></description>'
else:
    print(f"  (no release notes: {args.notes} doesn't exist)")

item = f"""        <item>
            <title>Encore {escape(args.release)}</title>
            <pubDate>{formatdate(localtime=True)}</pubDate>
            <sparkle:version>{escape(args.build)}</sparkle:version>
            <sparkle:shortVersionString>{escape(args.release)}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>{escape(args.minimum_system)}</sparkle:minimumSystemVersion>{description}
            <enclosure url="{escape(args.url, {'"': '&quot;'})}" type="application/x-apple-diskimage" {args.enclosure.strip()}/>
        </item>
"""

feed = open(args.appcast, encoding="utf-8").read() if os.path.exists(args.appcast) else HEAD
# Drop an earlier copy of this build, then put the new one first.
feed = re.sub(
    r"        <item>(?:(?!</item>).)*<sparkle:version>" + re.escape(args.build) + r"</sparkle:version>.*?</item>\n",
    "", feed, flags=re.S)
anchor = feed.find("        <item>")
if anchor < 0:
    anchor = feed.find("    </channel>")
feed = feed[:anchor] + item + feed[anchor:]
os.makedirs(os.path.dirname(os.path.abspath(args.appcast)), exist_ok=True)
open(args.appcast, "w", encoding="utf-8").write(feed)
