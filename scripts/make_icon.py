# Create a standalone, opaque 1024px app icon using only stdlib.
import struct, zlib, pathlib
N=1024
def chunk(kind, payload):
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind+payload)&0xffffffff)
rows=[]
for y in range(N):
    row=bytearray([0])
    for x in range(N):
        color=(9+int(11*y/N), 21+int(34*y/N), 38+int(32*y/N))
        # Rounded screen, calculated with corner-distance.
        dx=max(abs(x-512)-285,0); dy=max(abs(y-512)-200,0)
        d=dx*dx+dy*dy
        if d<=80*80: color=(34,211,238)
        if d<=54*54 and abs(x-512)<339 and abs(y-512)<254: color=(12,29,47)
        if 430<=x<=655 and abs(y-512)<=150*(655-x)/225: color=(34,211,238)
        row.extend(color)
    rows.append(bytes(row))
data=b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",N,N,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"".join(rows),9))+chunk(b"IEND",b"")
p=pathlib.Path("App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
p.parent.mkdir(parents=True,exist_ok=True)
p.write_bytes(data)
