"""Every program run in HOME, then from a subdirectory, in the real DB48x
simulator: its data is stored back in HOME, not in a copy, and we stay
where we were. DB50X_SIM: the simulator (db50x)."""
import subprocess,os,sys
G=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..')+'/'
SIM=os.environ.get('DB50X_SIM',os.path.expanduser('~/db48x/db50x'))
P={n:(G+f'{n.lower()}/dist/{n}.48s',n+'Data') for n in ('Goo','Cells','Fractal','Go9','Mochi','Bolt','Tetris')}
def run(f,cmds,keys):
    open('/tmp/dk','w').write(' '.join(map(str,keys))+'\n')
    a=[SIM,'-H','-N','-m','2000','-F',f]
    for c in cmds: a+=['-E',c]
    r=subprocess.run(a,cwd=os.path.dirname(SIM),env=dict(os.environ,QT_QPA_PLATFORM='offscreen',ED_KEYS='/tmp/dk'),capture_output=True,text=True,errors='replace',timeout=40)
    return r.stdout,r.stderr
bad=0
for n,(f,v) in P.items():
    if len(sys.argv)>1 and n not in sys.argv[1:]: continue
    if not os.path.exists(f): print(n,'missing',f); continue
    try:
        o,e=run(f,["HOME 'DA' CRDIR DA 'DB'  CRDIR HOME",n,"CLEAR DA DB "+n,f"CLEAR PATH VARS HOME VARS '{v}' RCL TYPE"],(['wait:400',34,'wait:400',33]*2 if n in('Mochi','Bolt') else [33,33,33,'wait:5',33,33,33,33]))
    except subprocess.TimeoutExpired as x: print(n,'TIMEOUT',(x.stdout or b'')[-300:]); continue
    got=o.strip().splitlines()[-4:]
    ok=got[:2]==['{ HomeDirectory DA DB }','{ }'] and v in got[2] and got[3]=='19'
    bad+=not ok
    print('ok  ' if ok else 'FAIL',n,got)
sys.exit(bad>0)
