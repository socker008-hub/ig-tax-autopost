import sys
PS=8192
a=open(sys.argv[1],'rb').read(); b=open(sys.argv[2],'rb').read()
n=min(len(a),len(b))//PS
for k in range(n):
    pa=a[k*PS:(k+1)*PS]; pb=b[k*PS:(k+1)*PS]
    if pa!=pb and pa[:16]==pb[:16]:
        diff=[i for i in range(PS) if pa[i]!=pb[i]]
        first=diff[0]
        blk_first=first//16
        tail_blocks=PS//16-blk_first
        diff_blocks=len({i//16 for i in diff})
        print(f"page {k+1}: first diff byte {first} (block {blk_first}), diff bytes {len(diff)}, diff blocks {diff_blocks}/{tail_blocks} blocks after first diff")
