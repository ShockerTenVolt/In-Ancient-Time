"""Build or compare a read-only multiplayer file report. Requires Python 3.10+.
Only explicitly selected mod directories are inspected. The report contains
mod IDs, order, selected version folders, relative file names and SHA-256
digests. Do not publish your server configuration or send anyone your save.
"""
import argparse,hashlib,json,re,sys
from pathlib import Path
def digest(f):
 h=hashlib.sha256()
 with f.open('rb') as stream:
  for block in iter(lambda:stream.read(1024*256),b''):h.update(block)
 return h.hexdigest()
def textfile(p):return p.read_text(encoding='utf-8-sig',errors='replace')
def settings(p):return {k.lower():v.strip() for k,v in re.findall(r'(?m)^[ \t]*([a-zA-Z0-9_]+)[ \t]*=([^\r\n]*)',textfile(p))}
def split(v):return [s.strip().lstrip('\\')for s in v.split(';')if s.strip().lstrip('\\')]
def selection(p):
 if p.suffix.lower()=='.ini':
  conf=settings(p)
  if conf.get('doluachecksum','true').lower()!='true':raise ValueError('Enable DoLuaChecksum before testing joins.')
  ids=split(conf.get('mods',''))
  if not ids:raise ValueError('No Mods list in this configuration.')
  maps=split(conf.get('map',''))
  expected='Dartford Afterfall' if 'DartfordAfterfall'in ids else 'In Ancient Time'
  if not maps or maps[0]!=expected:raise ValueError('First map and mod identity do not agree.')
 else:ids=[i.strip().lstrip('\\')for i in re.findall(r'(?m)^\s*mod\s*=\s*([^,\r\n]+),?',textfile(p))]
 if not ids or len(ids)!=len(set(i.lower() for i in ids)):raise ValueError('Missing or repeated mod ID in this list.')
 if len({'InAncientTime','DartfordAfterfall'}.intersection(ids))!=1:raise ValueError('Choose exactly one map identity for the world.')
 return ids
def version(s):
 if not re.fullmatch(r'42(?:\.\d+){0,3}',s):raise ValueError('Specify a numeric Build 42 version.')
 return tuple(map(int,(s+'.0.0.0').split('.')[:4]))
def catalog(local,ws,build):
 maxv=version(build);candidates={}
 paths=[p for p in local.glob('*')if p.is_dir()]
 for base in ws:
  if not base.is_dir():raise ValueError('Workshop path not found. Select the folder ending in 108600.')
  paths.extend(base.glob('*/mods/*'))
 for mod in sorted(set(p.resolve()for p in paths)):
  if not mod.is_dir():continue
  found={}
  for file in mod.glob('*/mod.info'):
   branch=file.parent.name
   if branch=='common':v=(0,0,0,0)
   elif re.fullmatch(r'42(?:\.\d+){0,3}',branch):v=version(branch)
   else:continue
   if v>maxv:continue
   id=settings(file).get('id','')
   if id:found[branch]=v,id
  if found:
   branch=max(found,key=lambda b:found[b][0])
   id=found[branch][1]
   candidates.setdefault(id,[]).append((mod,branch))
 return candidates
def hashes(base,branch):
 files={}
 for part in sorted({branch,'common'}):
  folder=base/part
  if not folder.is_dir():continue
  info=folder/'mod.info'
  if info.is_file():
   if not info.resolve().is_relative_to(base):raise ValueError('Linked definition outside mod directory')
   files[part+'/mod.info']=digest(info)
  for media in folder.iterdir():
   if media.name.lower()!='media' or not media.is_dir():continue
   for tree in media.iterdir():
    if not tree.is_dir()or tree.name.lower()not in ('lua','scripts','maps','binmap','basement_access'):continue
    for f in tree.rglob('*'):
     if f.suffix.lower()not in ('.lua','.txt','.json','.pzby','.script','.translation')or not f.is_file():continue
     if not f.resolve().is_relative_to(base):raise ValueError('Outside mod directory')
     rel=f.relative_to(base).as_posix()
     if any(ord(ch)<32 for ch in rel):raise ValueError('Unexpected file name')
     files[rel]=digest(f)
 return files
def report(local,ws,build,ids):
 cat=catalog(local,ws,build);items=[];bad=[]
 if cat.get('InAncientTime') and cat.get('DartfordAfterfall'):raise ValueError('DUPLICATE map identities. Keep only the identity used by the save.')
 if len({'InAncientTime','DartfordAfterfall'}.intersection(ids))!=1 or len(ids)!=len(set(ids)):raise ValueError('Invalid map or duplicate mod in reference')
 for i,id in enumerate(ids):
  if len(cat.get(id,[]))!=1:
   bad.append(('MISSING 'if not cat.get(id)else'DUPLICATE ')+id);continue
  base,branch=cat[id][0]
  fields=settings(base/branch/'mod.info')
  for field,op in [('versionmin',-1),('versionmax',1)]:
   lim=fields.get(field,'')
   if re.fullmatch(r'42(?:\.\d+){0,3}',lim)and ((op<0 and version(build)<version(lim))or(op>0 and version(build)>version(lim))):bad.append(f'{id} declares {field}={lim} for build {build}')
  for req in re.split('[;,]',fields.get('require','')):
   req=req.strip().lstrip('\\')
   if req and req not in ids:bad.append(f'{id} requires {req}')
   elif req and ids.index(req)>i:print(f'WARN load {req} before {id}')
  items.append(dict(id=id,branch=branch,files=hashes(base,branch)))
 if bad:raise ValueError('\n'.join(bad))
 return dict(schema=1,build=build,mods=items)
def compare(ref,got):
 if ref.get('schema')!=1:raise ValueError('Unsupported reference format')
 errors=[]
 if ref['build']!=got['build']:errors.append('Game build differs')
 a=ref['mods'];b=got['mods']
 if [i['id']for i in a]!=[i['id']for i in b]:errors.append('The mod list or order differs.')
 other={item['id']:item for item in b}
 for row in a:
  id=row['id']
  if id not in other:errors.append('MISSING '+id);continue
  pair=other[id]
  if row['branch']!=pair['branch']:errors.append('Different active folder for '+id)
  for k in sorted(row['files'].keys()|pair['files'].keys()):
   if row['files'].get(k)!=pair['files'].get(k):errors.append('DIFFERENT '+id+' / '+k)
 return errors
def main():
 ap=argparse.ArgumentParser(description=__doc__)
 ap.add_argument('--mods',required=True,type=Path,help='Local mods folder')
 ap.add_argument('--workshop',type=Path,action='append',default=[],help='Steam library content/108600 folder. Repeat if needed.')
 ap.add_argument('--ini',type=Path,help='Server INI or a test mod list')
 ap.add_argument('--build',help='Game build, e.g. 42.23.0')
 g=ap.add_mutually_exclusive_group(required=True)
 g.add_argument('--out',type=Path,help='Create a new JSON file')
 g.add_argument('--compare',type=Path,help='Compare files with a host report')
 a=ap.parse_args()
 if not a.mods.is_dir():ap.error('Choose an existing mods directory.')
 if a.out and not(a.ini and a.build):ap.error('Generating a reference needs --ini and --build.')
 if a.out and a.out.suffix.lower()!='.json':ap.error('Choose a new .json reference file.')
 ref=json.loads(textfile(a.compare))if a.compare else None
 ids=selection(a.ini)if a.ini else [r['id']for r in ref['mods']]
 res=report(a.mods,a.workshop,a.build or ref['build'],ids)
 print(len(ids),'mods,',sum(len(r['files'])for r in res['mods']),'mod definitions, Lua, scripts and map support files')
 if ref:
  diffs=compare(ref,res)
  for line in diffs[:25]:print(line)
  print(len(diffs),'differences. Check the exact game build, Java extensions and map ZIP separately.')
  return int(bool(diffs))
 with a.out.open('x',encoding='utf8')as f:json.dump(res,f,ensure_ascii=True,separators=(',',':'))
 print('Report created. Share only the JSON. Keep the INI private.')
 return 0
if __name__=='__main__':
 try:sys.exit(main())
 except (OSError,KeyError,ValueError,TypeError)as err:print('Check incomplete.',err);sys.exit(2)
