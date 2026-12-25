# Runs a list of "cmd [windowId|W]" / "sleep N" steps against one long-running app process. W = window made by "window".
import sys,subprocess,time,json,queue,threading
p=subprocess.Popen(['build/Safari Bridge Spike.app/Contents/MacOS/SafariBridgeSpike','serve','build/cap.png'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,bufsize=1)
q=queue.Queue(); threading.Thread(target=lambda:[q.put(l) for l in p.stdout],daemon=True).start()
W=None; T=None
def drain(t,want=None):
  end=time.time()+t; got=0
  while time.time()<end:
    try: d=json.loads(q.get(timeout=.05))
    except queue.Empty: continue
    if d.get('id') and d.get('id')==want:
      got+=1; d['ms']=round((time.time()-t0)*1000); end=min(end,time.time()+.7)
    if 'at' in d: d['worker_age_s']=round((d.pop('at')-d.pop('startedAt'))/1000,1)
    if d.get('id')!=want and d.get('id'): d['late']=True
    print('  ',json.dumps(d),flush=True); globals().update(W=d.get('windowId',W),T=T or (d.get('instance') if d.get('id') else None))
  return got
drain(1.5)
for n,s in enumerate(sys.argv[1:]):
  a=s.split(); print('>',s,flush=True)
  if a[0]=='cover': p.stdin.write('cover x\n'); drain(2); continue
  if a[0]=='sleep': drain(float(a[1])); continue
  if 'W' in a:
    if not W: print('   no window'); continue
    a[a.index('W')]=str(W)
  if T: a.append(T)  # after the first reply, talk to that profile only
  for attempt in (1,2):
    t0=time.time(); i=f'r{n}{attempt}'
    p.stdin.write(' '.join([a[0],i,*a[1:]])+'\n')
    if drain(5,i): break
    print('   no reply, attempt',attempt)
p.stdin.close(); p.wait(5)
