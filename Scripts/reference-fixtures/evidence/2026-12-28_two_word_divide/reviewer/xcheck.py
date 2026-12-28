import struct, sys
sys.path.insert(0, '.')
from dwdiv import div2, err_u2
rows = """b912858d4a606f9e	35aa58f76a31cbfc	39f075b510dd71d6	369dce4b631980f0	bf120119807a2c0c	3ba78dd301307a18
c041abd76231ccfe	bce3112a72933cea	375119e1724b53ab	b3ffc31470416580	c8e0889009fdec1a	c3bdf08900000000
3ff0000000000001	bc918a8e8f547ed6	3fefffffffffffff	3c8e8db095f377c2	3ff0000000000001	bc4a2cdb49c75780
d0108eb8dcb33f92	ccbe5a6655f2c874	b300000000000000	2f9f331ec14ef834	5d008eb8dcb33f93	d9a180e333ccde20
c3b217d4fa873b5e	c05c5bd74d27c4ce	f290a1168af1f900	6f36de9404da01c2	1111689047c1a9a6	d90274b1e19af20
b1275d5f0413b214	0	4c428013e28b61b6	48efb665362bc3ac	a4d434fe2f9955f7	21144f00f0fbf100
30014197d43bc03a	acb0000000000000	37b030802ce9bfc8	3460000000000000	38410de584a2562e	b4eb83b7cae01b70"""
d = lambda h: struct.unpack('>d', struct.pack('>Q', int(h,16)))[0]
for r in rows.splitlines():
    v = [d(f) for f in r.split()]
    z = div2(*v[:4])
    print(z == (v[4], v[5]), round(float(err_u2(*v[:4], *z)),4))
