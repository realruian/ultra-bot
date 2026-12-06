# 生成 Ultra Bot Max 接线图 SVG
INK='#26251e'; SUB='#8a897f'; FAINT='#c9c8c1'; LINE='#dcdbd5'; RED='#cf2d56'; AMB='#c8920e'; ORG='#f54e00'; CARD='#f2f1ed'
o=[]; A=o.append
def t(x,y,s,c=INK,n=14,a='start',w=400,mono=False):
    f='ui-monospace,SF Mono,Menlo,monospace' if mono else '-apple-system,PingFang SC,Helvetica Neue,sans-serif'
    A(f'<text x="{x}" y="{y}" fill="{c}" font-size="{n}" text-anchor="{a}" font-weight="{w}" font-family="{f}">{s}</text>')
def ln(x1,y1,x2,y2,c=INK,w=1.5,d=''):
    A(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{c}" stroke-width="{w}"{" stroke-dasharray=%s"%chr(34)+d+chr(34) if d else ""}/>')
def rc(x,y,w,h,c=INK,f='none',r=6,sw=1.5):
    A(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{f}" stroke="{c}" stroke-width="{sw}"/>')
def ci(x,y,r,c=INK,f='none',sw=1.5): A(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{f}" stroke="{c}" stroke-width="{sw}"/>')
W,H=1080,640
# ---------- 左：40 针排座 ----------
t(40,40,'按键 → 40 针排座',INK,20,w=600)
t(40,64,'开发板背面朝上、排座在靠近你的一侧，只画最右边 11 列（列号从右往左数）',SUB,13)
inner=['3V3','SDA','SCL','29','GND','21','20','28','3V3','3','2']
outer=['5V','5V','GND','TXD','RXD','22','GND','5','4','GND','35']
X=lambda n:600-(n-1)*48   # 第 n 列的 x
YI,YO=196,226
rc(X(11)-26,YI-22,X(1)-X(11)+52,(YO-YI)+44,INK,CARD,6)
ln(X(11)-26,YI+15,X(11)-60,YI+15,FAINT,1.5,'4 4'); t(X(11)-64,YI+20,'…',FAINT,16,'end')
use={('i',9):(RED,'左键 V'),('i',7):(AMB,'左键 S'),('i',5):(INK,'左键 G'),('i',6):(AMB,'右键 S'),('i',1):(RED,'右键 V'),('o',7):(INK,'右键 G')}
for n in range(1,12):
    x=X(n); t(x,YO+58,str(n),FAINT,11,'middle',mono=True)
    for row,y,name in (('i',YI,inner[n-1]),('o',YO,outer[n-1])):
        u=use.get((row,n)); five=(row=='o' and n in (1,2))
        if u: ci(x,y,8,u[0],u[0])
        else: ci(x,y,7,RED if five else FAINT,'#fff',2 if five else 1.5)
        ny=YI-32 if row=='i' else YO+40
        t(x,ny,name,(u[0] if u else (RED if five else SUB)),12,'middle',600 if (u or five) else 400,mono=True)
# 引出标签：里排往上，外排往下
lab_i=[(9,114),(7,90),(6,114),(5,90),(1,114)]
for n,y in lab_i:
    c,s=use[('i',n)]; ln(X(n),YI-46,X(n),y+6,c,1.2); t(X(n),y,s,c,13,'middle',600)
c,s=use[('o',7)]; ln(X(7),YO+66,X(7),YO+82,c,1.2); t(X(7),YO+98,s,c,13,'middle',600)
t(X(1)+28,YO+5,'← 5V，别接',RED,12,'start',600)
t(X(11)-26,YO+128,'行号：上排 = 里排（离板边远），下排 = 外排（离板边近）',SUB,12)
# ---------- 左下：按键模块 ----------
t(40,412,'按键模块（HS-KEY1L ×2）',INK,16,w=600)
def module(x,y,name,gpio):
    rc(x,y,190,120,INK,'#fff',8); ci(x+60,y+60,22,INK,CARD); ci(x+60,y+60,12,INK,'#fff')
    t(x+60,y+108,name,INK,13,'middle',600)
    for i,(p,c,to) in enumerate((('S',AMB,gpio),('V',RED,'3V3'),('G',INK,'GND'))):
        py=y+30+i*30; rc(x+168,py-9,22,18,INK,CARD,3,1.2); t(x+179,py+4,p,INK,11,'middle',600,True)
        ln(x+190,py,x+236,py,c,3); ci(x+240,py,4,c,c)
        t(x+252,py+5,f'→ {to}',c if c!=INK else INK,13,'start',600)
module(40,432,'左键','GPIO20'); module(370,432,'右键','GPIO21')
t(40,590,'模块自带线（黄 S / 红 V / 黑 G）是母头，排座也是母座：中间接公对母杜邦线，或插一截 2.54 排针。',SUB,12)
t(40,610,'V 只接 3V3：模块自带上拉，接 5V 会把 5V 灌进芯片引脚。',RED,12,w=600)
# ---------- 右：声音和电源 ----------
RX=770
ln(RX-30,30,RX-30,620,LINE,1)
t(RX,40,'声音和电源',INK,20,w=600)
t(RX,64,'用 reSpeaker XVF3800 四麦阵列时',SUB,13)
def box(x,y,w,h,s,sub=''):
    rc(x,y,w,h,INK,'#fff',8); t(x+w/2,y+h/2+(0 if sub else 5),s,INK,14,'middle',600)
    if sub: t(x+w/2,y+h/2+20,sub,SUB,11,'middle')
box(RX,100,280,64,'开发板','ESP32-P4 4C')
box(RX,250,280,64,'XVF3800 四麦阵列','元件面朝上')
box(RX,400,130,56,'扬声器')
box(RX+150,400,130,56,'5V 电源','手机充电头')
# 开发板 USB-A → XVF USB-C
ln(RX+70,164,RX+70,250,ORG,3); t(RX+80,200,'USB 线',ORG,13,w=600); t(RX+80,218,'板子 USB-A → 阵列 USB-C',SUB,11)
# 扬声器 → XVF
ln(RX+65,314,RX+65,400,AMB,3); t(RX+75,350,'喇叭口',AMB,13,w=600); t(RX+75,368,'扬声器插阵列，不插板子',SUB,11)
# 电源 → 开发板 USB-C
A(f'<path d="M{RX+215} 400 V340 H{RX+300} V132 H{RX+280}" fill="none" stroke="{RED}" stroke-width="3"/>')
t(RX+226,385,'USB-C',RED,13,w=600)
t(RX+226,234,'',SUB,11)
t(RX,500,'开发板两个 USB-C 都能供电，任选一个。',SUB,12)
t(RX,520,'开机时插着阵列就自动用它收音放音，',SUB,12)
t(RX,538,'中途拔插要重启。',SUB,12)
t(RX,572,'不用四麦阵列：扬声器插开发板的',INK,12,w=600)
t(RX,590,'喇叭座，用板载两个麦克风。',INK,12,w=600)
svg=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}"><rect width="{W}" height="{H}" fill="#f7f7f4"/>'+''.join(o)+'</svg>'
open('wiring-max.svg','w').write(svg)
