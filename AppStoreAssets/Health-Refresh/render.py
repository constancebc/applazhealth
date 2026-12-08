"""Render the five requested App Store panels in one iPhone and one iPad size."""
import math,json,zipfile
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont,ImageFilter
OUT=Path(__file__).resolve().parent
ROOT=OUT.parents[1]
NATIVE=ROOT/'DesignPreviews'/'dec3-fixes'
OLD=OUT/'native-captures'/'iphone'
FONT='/System/Library/Fonts/Avenir Next.ttc'
def font(size,bold=True): return ImageFont.truetype(FONT,round(size),index=2 if bold else 5)
def background(w,h):
 im=Image.new('RGB',(180,300)); p=im.load()
 for y in range(300):
  for x in range(180):
   a=math.exp(-((x/180-.1)**2+(y/300-.2)**2)/.4)
   b=math.exp(-((x/180-.9)**2+(y/300-.5)**2)/.45)
   c=math.exp(-((x/180-.45)**2+(y/300-.95)**2)/.3)
   p[x,y]=(int(250-25*a-20*c),int(247-12*a-25*b-23*c),int(249+3*a-37*b-7*c))
 return im.resize((w,h),Image.Resampling.BICUBIC).convert('RGBA')
def centered(im,text,y,size):
 ImageDraw.Draw(im).multiline_text((im.width/2,y),text,font=font(size),fill='#111111',anchor='ma',align='center',spacing=round(size*.05))
def laurel(im,cx,cy,size,side):
 d=ImageDraw.Draw(im); points=[]
 for i in range(22):
  t=i/21; x=cx+side*size*(.08+.34*math.sin(t*math.pi*.88)); y=cy+size*(.5-t)
  points.append((x,y))
  if i%2==0 and i>0:
   for direction in [-1,1]:
    angle=(-math.pi/2+side*direction*.9); length=size*.12; width=size*.035
    ex=x+math.cos(angle)*length; ey=y+math.sin(angle)*length
    mid=((x+ex)/2,(y+ey)/2); perp=(-math.sin(angle)*width,math.cos(angle)*width)
    d.polygon([(x,y),(mid[0]+perp[0],mid[1]+perp[1]),(ex,ey),(mid[0]-perp[0],mid[1]-perp[1])],fill='#24242a')
 d.line(points,fill='#24242a',width=max(2,round(size*.009)))
def phone(path,sw):
 shot=Image.open(path).convert('RGB'); sh=round(sw*shot.height/shot.width); b=round(sw*.025)
 im=Image.new('RGBA',(sw+b*2+12,sh+b*2+12)); d=ImageDraw.Draw(im)
 d.rounded_rectangle((3,0,sw+b*2+8,sh+b*2+10),radius=round(sw*.15),fill='#090909',outline='#48484b',width=max(2,round(sw*.003)))
 shot=shot.resize((sw,sh),Image.Resampling.LANCZOS); mask=Image.new('L',(sw,sh));ImageDraw.Draw(mask).rounded_rectangle((0,0,sw,sh),radius=round(sw*.125),fill=255)
 im.paste(shot,(b+6,b+5),mask)
 d.rounded_rectangle((b+6+sw*.36,b+5+sw*.025,b+6+sw*.64,b+5+sw*.085),radius=round(sw*.035),fill='#050505')
 d.rounded_rectangle((0,sh*.2,5,sh*.28),radius=2,fill='#171719'); d.rounded_rectangle((im.width-5,sh*.26,im.width,sh*.37),radius=2,fill='#171719')
 return im

def place(im,device,x,y):
 shadow=Image.new('RGBA',im.size); silhouette=Image.new('RGBA',device.size,(14,17,32,0));silhouette.putalpha(device.getchannel('A').point(lambda a:round(a*.21)))
 shadow.alpha_composite(silhouette,(x+8,y+25));im.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(25)))
 im.alpha_composite(device,(x,y))
def wrapped(text,f,width):
 words=text.split();lines=[];line=''
 for word in words:
  trial=(line+' '+word).strip()
  if f.getlength(trial)>width and line:lines.append(line);line=word
  else:line=trial
 return '\n'.join(lines+[line])
SLIDES=[('01-goal-tracking','Small Steps.\nBig Goals.','notebooks.png'),('02-daily-habits','Build Daily\nHabits','checklist.png'),('03-ask-notebooks','Chat With\nNotes','note-chat.png'),('04-insights','Track\nProgress','insights.png'),('05-what-people-say','What People\nAre Saying','checklist.png')]
records=[]
for folder,w,h in [('iphone-medium-1206x2622',1206,2622),('ipad-2064x2752',2064,2752)]:
 dest=OUT/folder;dest.mkdir(parents=True,exist_ok=True)
 for stale in dest.glob('*.png'):stale.unlink()
 for i,(name,title,source) in enumerate(SLIDES):
  im=background(w,h); tablet=w>1500
  if i==0:
   centered(im,title,round(h*.075),w*(.064 if tablet else .069))
   text_width=max(font(w*(.064 if tablet else .069)).getlength(line) for line in title.splitlines())
   left=(w-text_width)/2+w*(.005 if tablet else .03)
   wreath_size=w*(.19 if tablet else .27)
   laurel(im,left,h*.13,wreath_size,-1);laurel(im,w-left,h*.13,wreath_size,1)
  else:centered(im,title,round(h*.045),w*(.065 if tablet else .078))
  path=(OLD/source) if source=='newsfeed.png' else NATIVE/source
  if i==4:
   device=phone(path,round(w*(.46 if tablet else .72))).rotate(-12,resample=Image.Resampling.BICUBIC,expand=True)
   phone_y=round(h*(.43 if tablet else .38))
   d=ImageDraw.Draw(im);rw=round(w*(.60 if tablet else .83));x=(w-rw)//2;y=round(h*.175);rh=round(h*(.145 if tablet else .16))
   if tablet:
    header_bottom=d.multiline_textbbox((w/2,round(h*.045)),title,font=font(w*.065),anchor='ma',align='center',spacing=round(w*.065*.05))[3]
    phone_top=phone_y+device.getbbox()[1]
    y=round((header_bottom+phone_top-rh)/2)
   d.rounded_rectangle((x,y,x+rw,y+rh),radius=round(w*.035),fill=(255,255,255,200),outline=(255,255,255,235),width=2)
   fs=w*(.024 if tablet else .032); f=font(fs,False)
   for star in range(5):
    cx=x+w*.05+star*w*.045;cy=y+h*.03;r=w*.018
    points=[(cx+math.sin(k*math.pi/5)*(r if k%2==0 else r*.43),cy-math.cos(k*math.pi/5)*(r if k%2==0 else r*.43)) for k in range(10)]
    d.polygon(points,fill='#15151b')
   d.text((x+w*.035,y+h*.05),'AMAZING',font=font(w*.033),fill='#111111')
   quote='I love the app! The features are so good and i love it.'
   d.multiline_text((x+w*.035,y+h*.078),wrapped(quote,f,rw-w*.07),font=f,fill='#34343a',spacing=round(fs*.2))
   d.text((x+rw-w*.035,y+rh-h*.014),'iphoneuser323',font=font(w*.023,False),fill='#65656b',anchor='rs')
   place(im,device,(w-device.width)//2,phone_y)
  else:
   sw=round(w*(.44 if tablet else .75));device=phone(path,sw)
   y=h-device.height-round(h*.03)
   if i==0:y+=round(h*.07)
   place(im,device,(w-device.width)//2,y)
  file=dest/(name+'.png');im.convert('RGB').save(file)
  with Image.open(file) as check:assert check.size==(w,h) and check.mode=='RGB'
  records.append({'file':str(file.relative_to(OUT)),'pixels':[w,h],'alpha':False,'frame':'black iPhone','source':str(path.relative_to(ROOT)),'review':i==4})
 assert len(list(dest.glob('*.png')))==5
 sheet=Image.new('RGB',(5*300,round(300*h/w)),'white')
 for index,(name,*_) in enumerate(SLIDES):
  preview=Image.open(dest/(name+'.png')).resize((300,sheet.height),Image.Resampling.LANCZOS);sheet.paste(preview,(index*300,0))
 sheet.save(OUT/('ipad-overview.png' if tablet else 'iphone-medium-overview.png'))
(OUT/'validation.json').write_text(json.dumps(records,indent=2)+'\n')
with zipfile.ZipFile(ROOT/'AppStoreAssets'/'Applaz-Health-App-Store-Screenshots.zip','w',zipfile.ZIP_DEFLATED) as archive:
 for entry in records:archive.write(OUT/entry['file'],entry['file'])
print('Rendered exactly 5 iPhone and 5 iPad opaque RGB screenshots.')
