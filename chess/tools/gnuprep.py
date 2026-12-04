import re, sys
API = ['Version','Depth','PushInteger','PopInteger','PushUnsigned','PushReal','PopReal','PushFloat','PopFloat','PushText','PopText','Evaluate','Error','Interrupted']
src = open(sys.argv[1]).read()
src = re.sub(r'^(\s*)rpl\s+(\w+)', lambda m: f"{m.group(1)}ldr r12, [r9, #{API.index(m.group(2))*4}]\n{m.group(1)}blx r12", src, flags=re.M)
pre = ' .cpu cortex-m4\n' + ''.join(f' .equ {n}, {i*4}\n' for i, n in enumerate(API))
open(sys.argv[2], 'w').write(pre + src)
