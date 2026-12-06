import struct,sys
img=open('/tmp/data.img','rb')
def rd(o,n): img.seek(o); return img.read(n)
sb=rd(1024,1024)
bs=1024<<struct.unpack('<I',sb[24:28])[0]
ipg=struct.unpack('<I',sb[40:44])[0]; isz=struct.unpack('<H',sb[88:90])[0] or 128
first=struct.unpack('<I',sb[20:24])[0]
def inode(n):
    g=(n-1)//ipg; i=(n-1)%ipg
    gd=rd((first+1)*bs+g*32 if bs>1024 else 2*bs+g*32,32)
    it=struct.unpack('<I',gd[8:12])[0]
    return rd(it*bs+i*isz,isz)
def blocks(ino):
    d=struct.unpack('<I',ino[4:8])[0]; ptr=list(struct.unpack('<15I',ino[40:100]))
    out=list(ptr[:12])
    def ind(b,l):
        if b==0: return [0]*((bs//4)**l)
        a=struct.unpack('<%dI'%(bs//4),rd(b*bs,bs))
        if l==1: return list(a)
        r=[]
        for x in a: r+=ind(x,l-1)
        return r
    out+=ind(ptr[12],1)+ind(ptr[13],2)
    return out
def data(ino):
    size=struct.unpack('<I',ino[4:8])[0]|(struct.unpack('<I',ino[108:112])[0]<<32)
    r=bytearray()
    for b in blocks(ino):
        if len(r)>=size: break
        r+= rd(b*bs,bs) if b else b'\0'*bs
    return bytes(r[:size])
def lookup(path):
    n=2
    for p in path.strip('/').split('/'):
        for name,i in dirents(n):
            if name==p: n=i;break
        else: raise FileNotFoundError(p)
    return n
def dirents(n):
    d=data(inode(n)); o=0
    while o<len(d):
        i,rl,nl=struct.unpack('<IHB',d[o:o+7])
        if i: yield d[o+8:o+8+nl].decode(errors='replace'),i
        if rl==0:break
        o+=rl
if __name__=='__main__':
    p=sys.argv[1]; n=lookup(p); ino=inode(n)
    print('inode',n,'mode',oct(struct.unpack('<H',ino[0:2])[0]),'size',struct.unpack('<I',ino[4:8])[0],'flags',hex(struct.unpack('<I',ino[32:36])[0]),'blocks',struct.unpack('<I',ino[28:32])[0])
    if len(sys.argv)>2: open(sys.argv[2],'wb').write(data(ino))
