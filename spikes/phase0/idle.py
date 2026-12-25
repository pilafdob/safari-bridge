import re
s=open('session.py').read()
# reuse session.py, starting from a known profile and window: idle.py INSTANCE WINDOW steps...
import sys
inst,win=sys.argv[1:3]; sys.argv=['x']+sys.argv[3:]
s=s.replace('W=None; T=None',f'W={win}; T={inst!r}').replace('def drain','T0=T\ndef drain')
exec(s)
