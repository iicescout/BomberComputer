"""Wandelt Musikdateien fuer den ComputerCraft-Player um (DFPWM, in Teilen).

Benutzung: Dateien auf "Lied umwandeln.bat" ziehen.
Ergebnis:  Ordner "fertig/<Liedname>" mit Dateien wie Mein_Lied.1v3.dfpwm
"""
import math, os, re, subprocess, sys, unicodedata

import imageio_ffmpeg
import numpy as np
from numba import njit

TEIL = 40 * 8192          # 320 KB: unter dem Upload-Limit, 3 Teile passen auf einen Computer
HIER = os.path.dirname(os.path.abspath(__file__))
FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()


def laden(pfad, filter_=None):
    befehl = [FFMPEG, "-v", "error", "-i", pfad, "-vn"] + (["-af", filter_] if filter_ else [])
    r = subprocess.run(befehl + ["-ac", "1", "-ar", "48000", "-f", "s16le", "-"], capture_output=True)
    if r.returncode != 0 or not r.stdout:
        raise ValueError("Datei ist nicht lesbar: " + r.stderr.decode(errors="replace").strip()[:200])
    return np.frombuffer(r.stdout, np.int16).astype(np.float64) / 256


def dateiname(pfad):
    name = os.path.splitext(os.path.basename(pfad))[0]
    for a, b in {"ä": "ae", "ö": "oe", "ü": "ue", "Ä": "Ae", "Ö": "Oe", "Ü": "Ue", "ß": "ss"}.items():
        name = name.replace(a, b)
    name = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    name = re.sub(r"[\(\[].*?[\)\]]", "", name)
    name = re.sub(r"[^A-Za-z0-9]+", "_", name).strip("_")
    return name[:32].strip("_") or "Lied"


@njit
def kodieren(x, M):
    # Sucht die Bitfolge, deren dekodierter Ton dem Original am naechsten kommt
    n=len(x); bits=np.zeros(n,np.uint8); BL=48000
    Q_=np.zeros(M,np.int64);S_=np.zeros(M,np.int64);P=np.zeros(M,np.int64);Lp=np.zeros(M,np.int64);C=np.zeros(M);cnt=1
    q2=np.zeros(2*M,np.int64);s2=q2.copy();p2=q2.copy();l2=q2.copy();c2=np.zeros(2*M);par=q2.copy()
    back=np.zeros((BL,M),np.uint8); t=0.0; i=0
    while i<n:
        m=min(BL,n-i)
        for k in range(m):
            t+=(x[i+k]-t)*140/256
            j=0
            for a in range(cnt):
                for b in range(2):
                    tg=127 if b else -128; q=Q_[a]; s=S_[a]
                    v=q+((s*(tg-q)+512)>>10)
                    if v==q and v!=tg: v+=1 if b else -1
                    same=b==P[a]; z=1023 if same else 0
                    if s!=z: s+=1 if same else -1
                    if s<8: s=8
                    an=v if same else (v+q+1)>>1
                    l=Lp[a]+(((an-Lp[a])*140+128)>>8)
                    c=C[a]+(l-t)**2
                    dup=False
                    for d in range(j):
                        if q2[d]==v and s2[d]==s and p2[d]==b and l2[d]==l:
                            dup=True
                            if c<c2[d]: c2[d]=c; par[d]=a*2+b
                            break
                    if not dup:
                        q2[j]=v;s2[j]=s;p2[j]=b;l2[j]=l;c2[j]=c;par[j]=a*2+b;j+=1
            keep=min(M,j)
            for r in range(keep):
                bi=r
                for d in range(r+1,j):
                    if c2[d]<c2[bi]: bi=d
                q2[r],q2[bi]=q2[bi],q2[r]; s2[r],s2[bi]=s2[bi],s2[r]; p2[r],p2[bi]=p2[bi],p2[r]
                l2[r],l2[bi]=l2[bi],l2[r]; c2[r],c2[bi]=c2[bi],c2[r]; par[r],par[bi]=par[bi],par[r]
                Q_[r]=q2[r];S_[r]=s2[r];P[r]=p2[r];Lp[r]=l2[r];C[r]=c2[r]-c2[0] if r else 0.0; back[k,r]=par[r]
            cnt=keep
        weg=np.int64(0)
        for k in range(m-1,-1,-1):
            eintrag=np.int64(back[k,weg]); bits[i+k]=eintrag&1; weg=eintrag>>np.int64(1)
        # nur den besten Weg weiterfuehren
        cnt=1; i+=m
    return bits


def umwandeln(pfad):
    name = dateiname(pfad)
    print(f"\n{os.path.basename(pfad)}  ->  {name}")
    roh = laden(pfad)
    spitze = np.abs(roh).max()
    if spitze < 0.5:
        raise ValueError("Die Datei ist stumm")
    laut = 20 * math.log10(127 / spitze) + 3
    ton = laden(pfad, f"lowpass=f=11000,volume={laut:.1f}dB,"
                      "alimiter=limit=0.95:level=false:attack=3:release=60")
    ton = np.concatenate([ton, np.zeros(-len(ton) % 8)])
    print(f"  Laenge {len(ton) / 48000:.0f} Sekunden, wird umgewandelt ...")
    daten = np.packbits(kodieren(ton, 24), bitorder="little").tobytes()
    teile = math.ceil(len(daten) / TEIL)
    ziel = os.path.join(HIER, "fertig", name)
    os.makedirs(ziel, exist_ok=True)
    for alt in os.listdir(ziel):
        if re.fullmatch(re.escape(name) + r"\.\d+v\d+\.dfpwm", alt):
            os.remove(os.path.join(ziel, alt))
    for i in range(teile):
        with open(os.path.join(ziel, f"{name}.{i + 1}v{teile}.dfpwm"), "wb") as f:
            f.write(daten[i * TEIL:(i + 1) * TEIL])
    print(f"  Fertig: {teile} Teil(e), dafuer brauchst du {math.ceil(teile / 3)} Speicher-Computer")
    return ziel


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print('Zieh deine Musikdateien auf "Lied umwandeln.bat".')
    ziel = None
    for pfad in sys.argv[1:]:
        try:
            ziel = umwandeln(pfad)
        except Exception as fehler:
            print("  FEHLER:", fehler)
    if ziel and "--still" not in os.environ.get("KONVERTER", ""):
        os.startfile(os.path.join(HIER, "fertig"))
