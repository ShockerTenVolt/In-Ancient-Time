"""Prepare matching multiplayer compatibility files without changing any originals.
Use on a copy of a stopped server. The output is a private staging directory.
Only active and exactly recognised mods can contribute files. Python 3.10+.
"""
import argparse,hashlib,json,re,sys
from pathlib import Path
RULE_HASH='ad49ba75d4309bd387fb505429cc9c73fb2777999d0379f1507d2376871827d4'
def digest(data):
 return hashlib.sha256(data).hexdigest()
def settings(path):
 return {k.lower():v.strip() for k,v in re.findall(r'(?m)^[ \t]*(\w+)[ \t]*=([^\r\n]*)',path.read_text(encoding='utf-8-sig',errors='replace'))}
def safe(base,key):
 path=base/key
 if not path.resolve().is_relative_to(base.resolve()):raise ValueError('Path outside the selected folder')
 return path
def prepare(mods,workshop,ini,out):
 raw=Path(__file__).with_name('IAT-Fixes.json').read_bytes()
 # The release carries the same text edits as the Windows installer.
 if digest(raw.replace(b'\r\n',b'\n'))!=RULE_HASH:raise ValueError('Use the matching, unedited rule file from the kit.')
 cfg=settings(ini)
 if cfg.get('doluachecksum','true').lower()!='true':raise ValueError('Keep DoLuaChecksum enabled.')
 active=[i.strip().lstrip('\\')for i in cfg.get('mods','').split(';')if i.strip()]
 if not active or len(set(active))!=len(active) or len({'InAncientTime','DartfordAfterfall'}&set(active))!=1:raise ValueError('Select a valid map and active mod list.')
 if out.exists():raise ValueError('Use a new output directory.')
 bases=[]
 for root in (mods,workshop):
  if root is None:continue
  if not root.is_dir():raise ValueError('Input directory does not exist.')
  if out.resolve().is_relative_to(root.resolve()):raise ValueError('Choose an output folder outside the mod directories.')
  bases.append(root)
 if not bases:raise ValueError('Select a mods or Workshop folder.')
 pending={};status={};bad=[]
 for rule in json.loads(raw):
  mid=rule['id']
  if mid not in active:continue
  candidates=[]
  for base,prefix,key in ((mods,'mods',rule['folder']),(workshop,'108600',rule['workshop']+'/mods/'+rule['folder'])):
   if base is None:continue
   candidate=safe(base,key)
   if candidate.is_dir():candidates.append((candidate,Path(prefix)/key))
  if len(candidates)!=1:
   bad.append(mid+(' appears twice' if candidates else ' is missing from the selected folders'))
   continue
  folder,relative=candidates[0]
  info=safe(folder,rule['info'])
  if not info.is_file()or digest(info.read_bytes())!=rule['signature']or settings(info).get('id')!=mid:
   bad.append(mid+' has a different mod definition')
   continue
  count=0
  for spec in rule['files']:
   src=safe(folder,spec['path'])
   if not src.is_file():bad.append(mid+' is missing '+spec['path']);continue
   data=src.read_bytes()
   if digest(data)==spec['after']:continue
   if digest(data)!=spec['before']:
    bad.append(mid+' has a different '+spec['path'])
    continue
   for edit in spec['changes']:
    old=edit['find'].encode()
    if data.count(old)!=1:raise ValueError(mid+' has unexpected content.')
    data=data.replace(old,edit['replace'].encode())
   if digest(data)!=spec['after']:raise ValueError(mid+' failed output verification.')
   pending[relative/spec['path']]=data
   count+=1
  status[mid]=count
 if bad:raise ValueError('Nothing exported. Check the supported versions.\n'+'\n'.join(bad))
 out.mkdir(parents=True,exist_ok=False)
 for key,data in pending.items():
  target=safe(out,key)
  target.parent.mkdir(parents=True,exist_ok=True)
  with target.open('xb')as fp:fp.write(data)
  if target.read_bytes()!=data:raise ValueError('Discard incomplete output.')
 print('Checked',len(status),'supported active mods. Prepared',len(pending),'files. Originals unchanged.')
 for name,count in status.items():print(name, count if count else 'already matched')
 return pending
if __name__=='__main__':
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('--mods',type=Path)
 parser.add_argument('--workshop',type=Path,help='The content/108600 folder')
 parser.add_argument('--ini',type=Path,required=True)
 parser.add_argument('--out',type=Path,required=True)
 args=parser.parse_args()
 try:prepare(args.mods,args.workshop,args.ini,args.out)
 except (OSError,ValueError,KeyError)as exc:
  print('Preparation failed.',exc);sys.exit(2)
