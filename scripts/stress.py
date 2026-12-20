"""Generate a small, deliberately difficult set. Thomas reads English words with a French TTS engine."""
import array, os, random, pathlib, wave, subprocess, concurrent.futures
root=pathlib.Path(__file__).resolve().parents[1]/'.bench'
def write(src,dst,samples):
    dst.parent.mkdir(exist_ok=True,parents=True)
    with wave.open(str(dst),'wb') as f:
        f.setparams(src.getparams());f.writeframes(samples.tobytes())
def make(phrase):
    name=phrase+'.wav'
    dst=root/'Thomas'/name
    dst.parent.mkdir(exist_ok=True)
    if not dst.exists():subprocess.run(['say','-v','Thomas','-r','155','-o',str(dst),'--data-format=LEI16@16000',phrase],check=True)
    with wave.open(str(root/'Samantha'/name)) as f:
        x=array.array('h',f.readframes(f.getnframes()))
        rng=random.Random(phrase)
        noisy=array.array('h',(int(.021*v+rng.gauss(0,14)) for v in x))
        write(f,root/'quiet'/name,noisy)
        if ' ' in phrase:
            points=range(len(x)//4,len(x)*2//3,160)
            k=min(points,key=lambda k:sum(abs(i) for i in x[k:k+160]))
            write(f,root/'pauses'/name,x[:k]+array.array('h',[0]*4000)+x[k:])
phrases=['stop','there','pause','play','click','two','six','seven','nine','freeze','faster','slower','move left','scroll down','go back','show grid','show numbers','click twelve','double click','open Safari','type local voice control','pause listening','the next tab is interesting','the number seven','thanks for watching','the weather is quite warm','yes','confirm']
with concurrent.futures.ThreadPoolExecutor(2) as pool:list(pool.map(make,phrases))
