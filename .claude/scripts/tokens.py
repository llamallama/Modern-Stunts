# Tokens (input, cache write, cache read, output) a session and its agents used
# since START (epoch seconds); counts each API message once.
# usage: python3 .claude/scripts/tokens.py START [SESSION_ID]  (default: the newest session)
import calendar, glob, json, os, sys, time

project = os.path.expanduser('~/.claude/projects/-home-chris-personal-dev-stunts-improved')
since = float(sys.argv[1]) if len(sys.argv) > 1 else 0
if len(sys.argv) > 2:
	root = os.path.join(project, sys.argv[2])
else:
	root = max(glob.glob(project + '/*.jsonl'), key=os.path.getmtime)[:-6]
seen, tot = set(), [0, 0, 0, 0]
for f in [root + '.jsonl'] + glob.glob(root + '/subagents/**/*.jsonl', recursive=True):
	for line in open(f):
		try:
			d = json.loads(line)
		except ValueError:
			continue
		m = d.get('message') if isinstance(d, dict) else None
		if not isinstance(m, dict) or not m.get('usage') or not d.get('timestamp'):
			continue
		t = calendar.timegm(time.strptime(d['timestamp'][:19], '%Y-%m-%dT%H:%M:%S'))
		if t < since or (f, m.get('id')) in seen:
			continue
		seen.add((f, m.get('id')))
		u = m['usage']
		for i, k in enumerate(('input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens', 'output_tokens')):
			tot[i] += u.get(k, 0)
print(f"{sum(tot)/1e6:.1f}M (new input {tot[0]/1e6:.2f}M, cache write {tot[1]/1e6:.2f}M, "
	f"cache read {tot[2]/1e6:.1f}M, output {tot[3]/1e6:.2f}M) in {os.path.basename(root)}")
