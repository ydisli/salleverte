import subprocess,sys
o,c,w,h=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]); f=sys.argv[5:]; n=len(f)
a=[x for p in f for x in("-i",p)]
fl="".join(f"[{i}:v]scale={w}:{h}:force_original_aspect_ratio=decrease,pad={w}:{h}:(ow-iw)/2:(oh-ih)/2,setsar=1[v{i}];" for i in range(n))
fl+="".join(f"[v{i}]" for i in range(n))+f"xstack=inputs={n}:fill=black:layout="+"|".join(f"{i%c*w}_{i//c*h}" for i in range(n)) if n>1 else fl[:-1].replace("[v0]","")
subprocess.run(["ffmpeg","-v","error","-y",*a,"-filter_complex",fl,"-frames:v","1",o],check=True)
