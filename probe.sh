#!/bin/bash
set -u
OUT=/tmp/out; rm -rf "$OUT"; mkdir -p "$OUT/headers" "$OUT/web/exchange_assets" "$OUT/web/gov" "$OUT/web/synth" "$OUT/api" "$OUT/routes"
UA='Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'
fetch() { name="$1"; url="$2"; curl -sS -L -m 45 --compressed -A "$UA" -D "$OUT/headers/$name.hdr" -o "$OUT/web/$name" -w "$name %{http_code} %{size_download} %{content_type} %{url_effective}\n" "$url" 2>&1 || true; }
echo "### START $(date -u +%FT%TZ)"
fetch synth_root https://synthetix.io/
fetch synth_www https://www.synthetix.io/
fetch gov_root https://governance.synthetix.io/
fetch gov_mainjs https://governance.synthetix.io/main.js
fetch gov_mainmap https://governance.synthetix.io/main.js.map
fetch ex_root https://exchange.synthetix.io/
fetch ex_robots https://exchange.synthetix.io/robots.txt
fetch ex_manifest https://exchange.synthetix.io/manifest.json
python3 - <<'PY'
import re,os,subprocess,hashlib
OUT='/tmp/out/web'
UA='Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'
def fer(url, path, cap=8*1024*1024):
    r=subprocess.run(['curl','-sS','-L','-m','45','--compressed','-A',UA,'-o',path,'-w','%{http_code} %{size_download} %{content_type}','-D',path+'.hdr',url],capture_output=True,text=True)
    print(path.replace(OUT+'/',''), r.stdout.strip(), r.stderr.strip()[:80])
    return os.path.exists(path)
seen=set()
def crawl(host, seed_files, prefix):
    d=os.path.join(OUT,prefix); os.makedirs(d,exist_ok=True)
    queue=list(seed_files)
    for rel in queue:
        if len(seen) > 80: break
        key=host+rel
        if key in seen: continue
        seen.add(key)
        fn=rel.replace('/','_').replace('?','_')[:120]
        p=os.path.join(d,fn)
        url='https://'+host+'/'+rel.lstrip('/')
        if not fer(url,p): continue
        if os.path.getsize(p)>8*1024*1024: continue
        try: data=open(p,errors='ignore').read()
        except: continue
        for m in re.findall(r'(?:assets/|/assets/)[A-Za-z0-9_.@/-]+\.(?:js|css|mjs|json)', data):
            m=m.lstrip('/')
            if m not in queue and len(queue)<60: queue.append(m)
        for m in re.findall(r'["\'](/(?:src|static|_next|build|js)/[A-Za-z0-9_.@/-]+\.(?:js|css|mjs))', data):
            rr=m.lstrip('/')
            if rr not in queue and len(queue)<60: queue.append(rr)
# exchange seeds
try: ex=open(OUT+'/ex_root',errors='ignore').read()
except: ex=''
seeds=[]
for m in re.findall(r'(?:assets/|/assets/)[A-Za-z0-9_.@/-]+\.(?:js|css)', ex): seeds.append(m.lstrip('/'))
if not seeds: seeds=['assets/index-CtULfiAR.js']
crawl('exchange.synthetix.io', seeds, 'exchange_assets')
# gov
try: gov=open(OUT+'/gov_root',errors='ignore').read()
except: gov=''
gseeds=[m.lstrip('/') for m in re.findall(r'(?:src|href)="([^"]+)"', gov) if m.endswith('.js') or m.endswith('.css')]
crawl('governance.synthetix.io', gseeds, 'gov')
# synth
try: sy=open(OUT+'/synth_root',errors='ignore').read()
except: sy=''
sseeds=[m.lstrip('/') for m in re.findall(r'(?:src|href)="([^"]+)"', sy) if ('.js' in m or '.css' in m) and not m.startswith('http')]
crawl('synthetix.io', sseeds, 'synth')
PY
echo "### api probes"
B=https://exchange.synthetix.io
for spec in \
 "leaderboard|/api/leaderboard" \
 "referral_teams|/api/referral-teams" \
 "referral_teamlead|/api/referral-teamlead?address=0x0000000000000000000000000000000000000000" \
 "referral_teammembers|/api/referral-teammembers?address=0x0000000000000000000000000000000000000000" \
 "market_insights|/api/market-insights?symbol=BTC-USDT" \
 "market_insights_xss|/api/market-insights?symbol=%3Cb%3Exss%3C%2Fb%3E" \
 "market_cap|/api/market-cap?assets=BTC,ETH" \
 "funding_comparison|/api/funding-comparison" \
 "fear_greed|/api/fear-greed" \
 "altcoin|/api/altcoin-season" \
 "dvol|/api/dvol" \
 "global_metrics|/api/global-metrics" \
 "share_card|/api/share-card?symbol=BTC-USDT&side=long&leverage=10&pnlPercent=5&entryPrice=1&priceValue=2&isPositive=true&variant=mobile&timestamp=2026-01-01" \
 "share_card_xss|/api/share-card?symbol=%3Cimg%20src%3Dx%20onerror%3Dalert(1)%3E&side=long&leverage=10&pnlPercent=5&entryPrice=1&priceValue=2&isPositive=true&variant=mobile&timestamp=2026-01-01&referralCode=%22%3E%3Cscript%3Ealert(1)%3C%2Fscript%3E&referralLink=https%3A%2F%2Fevil.example&feeDiscountPercent=10" \
 "twitter_auth_noargs|/api/twitter/auth" \
 "twitter_auth_redir|/api/twitter/auth?redirect_uri=https%3A%2F%2Fexample.org%2Fcb" \
 "health|/api/health" "config|/api/config" "me|/api/me" "session|/api/session"; do
  n=${spec%%|*}; p=${spec#*|}
  curl -sS -m 30 --compressed -A "$UA" -D "$OUT/api/$n.hdr" -o "$OUT/api/$n.body" -w "$n code=%{http_code} size=%{size_download} ctype=%{content_type} redir=%{redirect_url}\n" "$B$p" 2>&1 || true
done
echo "### route probes"
for p in / /account /markets /portfolio /trade /leaderboard /referrals /competition /teams /terms /api /api/ /market/BTC-USDT /trade/BTC-USDT; do
  n=$(echo "$p" | tr '/' '_'); curl -sS -m 30 --compressed -A "$UA" -D "$OUT/routes/$n.hdr" -o "$OUT/routes/$n.body" -w "route $p code=%{http_code} size=%{size_download} ctype=%{content_type} redir=%{redirect_url}\n" "$B$p" 2>&1 || true
done
echo "### papi"
for p in /health /v1/info /v1/markets; do curl -sS -m 25 --compressed -A "$UA" -D "$OUT/api/papi$(echo $p|tr '/' '_').hdr" -o "$OUT/api/papi$(echo $p|tr '/' '_').body" -w "papi $p code=%{http_code} size=%{size_download} ctype=%{content_type}\n" "https://papi.synthetix.io$p" 2>&1 || true; done
echo "### headers summary"
for f in $(find /tmp/out -name '*.hdr' | sort); do echo "== ${f#/tmp/out/}"; head -1 "$f" | tr -d '\r'; grep -i -E '^(server|content-type|content-security-policy|x-frame|access-control|location|set-cookie|x-powered|cache-control|strict-transport):' "$f" | tr -d '\r' | head -12; done > "$OUT/headers_summary.txt"
echo "### DONE $(date -u +%FT%TZ)"
