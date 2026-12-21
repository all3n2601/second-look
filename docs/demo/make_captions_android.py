import subprocess
from PIL import Image, ImageDraw, ImageFont
F="/Users/all3n2601/Desktop/Hackathons/second-look/assets/fonts/Nunito-VF.ttf"
W,H,STRIP=720,1600,150
caps=[(0,8,"Splash, then Continue as guest","Android emulator, local Supabase backend"),
(8,19,"Live preview: virtual camera on a real photograph","Scan 1: strawberries"),
(19,28,"Shutter: downscale, strip EXIF, identify","Local edge function calling the real model"),
(28,41,"Use it: recipes, then I used it","Real recipe lookup"),
(41,51,"Scan 2: a wooden chair, live preview","Virtual camera on a real photograph"),
(51,62,"Real model: wooden dining chair","Give it opens the Give screen"),
(62,71,"Honest empty state: no chair listings nearby","Seeded listings cover other categories"),
(71,80,"Scan 3: an old phone, live preview","Virtual camera on a real photograph"),
(80,92,"Real answer: electronics, toss it right","Drop-off locations near Northeastern"),
(92,121,"Drop-offs (device location is off)","The location prompt is Android's own"),
(121,132,"Pick from a list: lithium battery","Hazardous item, chosen by hand"),
(132,151,"Don't put it in the bin: drop-off map","Local data, OpenStreetMap tiles"),
(151,158,"My impact: 3 things, real totals","Used 1, tossed right 2"),
(158,164,"Settings: privacy controls","Guest mode, data stays on the phone")]
imgs=[]
for i,(a,b,l1,l2) in enumerate(caps):
    im=Image.new("RGBA",(W,STRIP),(15,23,42,255)); d=ImageDraw.Draw(im)
    f1=ImageFont.truetype(F,27); f1.set_variation_by_name("Bold"); f2=ImageFont.truetype(F,22)
    d.text((W//2,55),l1,font=f1,fill="white",anchor="mm"); d.text((W//2,100),l2,font=f2,fill=(180,200,230),anchor="mm")
    im.save(f"cap{i}.png")
inputs=["-i","cat.mp4"]; 
for i in range(len(caps)): inputs+=["-i",f"cap{i}.png"]
fc="[0:v]scale=720:-2,pad=720:ih+%d:0:0:color=0x0f172a[b0];"%STRIP
for i,(a,b,_,_) in enumerate(caps):
    fc+=f"[b{i}][{i+1}:v]overlay=0:H-{STRIP}:enable='between(t,{a},{b})'[b{i+1}];"
fc=fc.rstrip(";")
subprocess.check_call(["ffmpeg","-y","-loglevel","error"]+inputs+["-filter_complex",fc,"-map",f"[b{len(caps)}]","-c:v","libx264","-crf","26","-pix_fmt","yuv420p","-r","30","out.mp4"])
