# usage: probe.py cmd [windowId]  -> sends a command to the extension and waits for its reply
import sys,subprocess,time,json,uuid
B='build/Safari Bridge Spike.app/Contents/MacOS/SafariBridgeSpike'
i=uuid.uuid4().hex[:6]; t=time.time()
def run(*a): return subprocess.run([B,*a],capture_output=True,text=True,timeout=8)
print(run('send',sys.argv[1],i,*sys.argv[2:3]).stdout.strip())
while time.time()-t<10:
  for l in run('collect','build/cap.png').stdout.split('\n'):
    if l:
      d=json.loads(l); d['worker_age_s']=round((d['at']-d['startedAt'])/1000,1); d['roundtrip_ms']=round(d['storedAt']-t*1000)
      for k in('at','startedAt','storedAt'): d.pop(k)
      print(json.dumps(d))
      if d.get('id')==i: sys.exit()
  time.sleep(.1)
print('NO REPLY')
