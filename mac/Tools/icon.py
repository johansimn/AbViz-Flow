import struct,sys,pathlib
def tag(name,b):
    return name.encode()+struct.pack('>I',len(b)+8)+b
parts=[]
for kind,n,retina in [('icp4',16,0),('icp5',32,0),('ic07',128,0),('ic08',256,0),('ic09',512,0),('ic11',16,1),('ic12',32,1),('ic13',128,1),('ic14',256,1),('ic10',512,1)]:
    content=pathlib.Path(f'build/AbViz.iconset/icon_{n}x{n}'+('@2x' if retina else '')+'.png').read_bytes()
    assert content.startswith(b'\x89PNG')
    parts.append(tag(kind,content))
pathlib.Path(sys.argv[1]).write_bytes(tag('icns',b''.join(parts)))
