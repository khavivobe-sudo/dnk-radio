((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,E,G,I,K,H,F,D={
b4R(d){var x,w,v,u
if(d==null||d.length===0)return null
x=C.e.P(d.toLowerCase())
w=B.buN.h(0,x)
if(w==null)w=x
for(v=0;v<10;++v){u=B.p0[v]
if(u.a===w)return u}for(v=0;v<10;++v){u=B.p0[v]
if(u.b.toLowerCase()===x)return u}return null},
Ly(d){var x,w=D.b4R(d)
if(w!=null)return w.b
x=C.e.P(d==null?"":d)
return x.length===0?"T\u1ef1 do":x},
cYh(d){return D.cpi(d)},
cpi(d){var x,w,v,u,t,s,r,q,p,o,n=null,m=d.h(0,"scheduledAt")
if(m==null)m=d.h(0,"startAt")
x=D.aMN(m==null?d.h(0,"scheduled_at"):m)
if(x==null){m=d.h(0,"startsAtMs")
w=D.cr5(m==null?d.h(0,"scheduledAtMs"):m)
if(w!=null)x=new A.b7(A.hN(w,0,!1),0,!1)}m=d.h(0,"id")
if(m==null)m=d.h(0,"scheduleId")
if(!(typeof m=="string"))m=m==null?"":A.m(m)
v=d.h(0,"title")
if(!(typeof v=="string"))v=v==null?"Ph\xf2ng Live":A.m(v)
u=x==null?new A.b7(Date.now(),0,!1).o5(36e8):x
t=d.h(0,"topic")
if(t==null)t=n
else t=typeof t=="string"?t:A.m(t)
s=d.h(0,"category")
if(s==null)s=d.h(0,"categoryCode")
if(s==null)s=n
else s=typeof s=="string"?s:A.m(s)
r=d.h(0,"coverUrl")
if(r==null)r=n
else r=typeof r=="string"?r:A.m(r)
q=d.h(0,"dj")
q=A.id(q==null?d.h(0,"host"):q)
p=d.h(0,"status")
if(!(typeof p=="string"))p=p==null?"scheduled":A.m(p)
o=d.h(0,"roomId")
if(o==null)o=n
else o=typeof o=="string"?o:A.m(o)
return new D.h0(m,v,u,t,s,r,q,p,o,D.un(d.h(0,"maxListeners"),100),D.cqQ(d.h(0,"subscribedByMe")),D.un(d.h(0,"subscriberCount"),0),D.aMN(d.h(0,"createdAt")))},
un(d,e){var x
if(A.eb(d))return d
if(typeof d=="number")return C.c.ag(d)
if(typeof d=="string"){x=A.dA(d,null)
return x==null?e:x}return e},
cr5(d){if(d==null)return null
if(A.eb(d))return d
if(typeof d=="number")return C.c.ag(d)
if(typeof d=="string")return A.dA(d,null)
return null},
cqQ(d){if(A.fQ(d))return d
if(typeof d=="number")return d!==0
if(typeof d=="string")return d==="true"||d==="1"
return!1},
aMN(d){var x
if(d==null)return null
if(d instanceof A.b7)return d.jC()
if(typeof d=="number")return new A.b7(A.hN(C.c.ag(d),0,!1),0,!1).jC()
x=A.mX(A.m(d))
return x==null?null:x.jC()},
md:function md(d,e){this.a=d
this.b=e},
h0:function h0(d,e,f,g,h,i,j,k,l,m,n,o,p){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=i
_.r=j
_.w=k
_.x=l
_.y=m
_.z=n
_.Q=o
_.as=p},
YU:function YU(d,e){this.c=d
this.a=e},
b0Z(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h=null,g=d.h(0,"kind"),f=J.ch(g==null?"admin_broadcast":g)
g=d.h(0,"style")
x=J.ch(g==null?"":g)
A:{if("royal_crimson"===x){g=B.bAF
break A}if("celestial_sakura"===x){g=B.vm
break A}g=f==="vip_gift"?B.vm:B.bAE
break A}w=A.c2(d.h(0,"remainingMs"))
v=w==null?h:C.c.ag(w)
w=A.c2(d.h(0,"durationMs"))
u=w==null?h:C.c.ag(w)
if(u==null)u=15e3
t=C.h.v(v==null?u:v,3500,3e4)
w=d.h(0,"senderName")
s=C.e.P(J.ch(w==null?"":w))
w=d.h(0,"receiverName")
r=C.e.P(J.ch(w==null?"":w))
w=d.h(0,"roomTitle")
q=C.e.P(J.ch(w==null?"":w))
w=d.h(0,"giftName")
p=C.e.P(J.ch(w==null?"":w))
w=d.h(0,"message")
if(w==null)w=d.h(0,"text")
o=C.e.P(J.ch(w==null?"":w))
w=f==="vip_gift"
if(w){n=q.length!==0?" t\u1ea1i ph\xf2ng \u300c"+q+"\u300d":""
m="\ud83c\udf20 "+s+" v\u1eeba t\u1eb7ng qu\xe0 VIP "+p+" \u0111\u1ebfn "+r+n+"!"}else m=o
n=d.h(0,"id")
n=J.ch(n==null?""+1000*Date.now():n)
l=o.length!==0?o:m
if(w)w="QU\xc0 VIP \u0110\u1ed8C QUY\u1ec0N"
else w=s.length!==0?"TH\xd4NG B\xc1O \xb7 "+s:"TH\xd4NG B\xc1O TO\xc0N PH\xd2NG"
k=A.c2(d.h(0,"senderVipTier"))
if(k!=null)C.c.ag(k)
k=d.h(0,"roomId")
k=k==null?h:J.ch(k)
j=q.length!==0?q:h
i=d.h(0,"giftEmoji")
if(i!=null)J.ch(i)
return new D.lH(n,f,l,w,k,j,t,g,h)},
bYg(d,e,f,g){var x=d.a
J.aA(x.save())
x.translate(e.a,e.b)
d.aZ(f)
d.T($.ctP(),g)
x.restore()},
Mf:function Mf(d,e){this.a=d
this.b=e},
lH:function lH(d,e,f,g,h,i,j,k,l){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.w=h
_.x=i
_.Q=j
_.as=k
_.at=l},
Fs:function Fs(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h},
aCW:function aCW(d,e){var _=this
_.d=$
_.bM$=d
_.a1$=e
_.c=_.a=null},
bYj:function bYj(d){this.a=d},
bYi:function bYi(d,e,f,g,h){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h},
bYh:function bYh(d,e){this.a=d
this.b=e},
auG:function auG(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
Oz:function Oz(d,e,f,g,h,i,j,k,l,m,n,o){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=i
_.r=j
_.w=k
_.x=l
_.y=m
_.z=n
_.Q=o},
aCV:function aCV(d,e,f,g,h){var _=this
_.b=d
_.c=e
_.d=f
_.e=g
_.a=h},
aai:function aai(){}},B
J=c[1]
A=c[0]
C=c[2]
E=c[52]
G=c[37]
I=c[49]
K=c[48]
H=c[29]
F=c[27]
D=a.updateHolder(c[16],D)
B=c[53]
D.md.prototype={}
D.h0.prototype={
gbwy(){var x=this.e
return D.Ly(x==null?this.d:x)}}
D.YU.prototype={
u(d){var x,w=null,v=this.c,u=v?7:10,t=v?3:5,s=C.G.j(0.86),r=A.F(999),q=A.a2(C.m.j(0.4),C.p,1),p=v?9:11
p=A.aC(F.GK,v?9:11,p)
x=A.aC(w,w,v?5:7)
return A.B(w,A.E(A.a([p,x,A.o("\u0110ang k\u1ebft n\u1ed1i l\u1ea1i",w,w,w,w,w,A.ak(w,w,C.r,w,w,w,w,w,"BeVietnamPro",w,w,v?9.5:11,w,w,C.a0,w,1.1,!0,w,w,w,w,w,w,w,w),w,w,w)],y.e),C.j,w,C.f,C.w,0,w,w),C.k,w,w,new A.x(s,w,q,r,w,w,C.o),w,w,w,w,new A.D(u,t,u,t),w,w,w)}}
D.Mf.prototype={
O(){return"PetalBannerTheme."+this.b}}
D.lH.prototype={}
D.Fs.prototype={
Z(){return new D.aCW(null,null)}}
D.aCW.prototype={
a8(){var x,w,v=this
v.af()
x=A.bt(null,A.cG(0,0,C.h.v(v.a.c.Q,2500,35e3),0),null,1,null,v)
x.dd()
w=x.cB$
w.b=!0
w.a.push(new D.bYj(v))
v.d=x
x.ho(0)},
aP(d){var x,w,v=this
v.b4(d)
x=v.a.c
if(d.c.a!==x.a){w=v.d
w===$&&A.e()
w.e=A.cG(0,0,C.h.v(x.Q,2500,35e3),0)
v.d.ho(0)}},
l(){var x=this.d
x===$&&A.e()
x.l()
this.aRA()},
biA(d){var x,w,v
switch(d.as.a){case 2:return B.ccc
case 1:return B.cce
case 3:x=d.at
if(x==null)x=B.aEN
w=A.ab(B.ak_,x,0.24)
w.toString
v=A.ab(B.aih,x,0.35)
v.toString
return new D.Oz(B.HT,w,B.HT,x,E.Ji,B.H_,x,B.ajp,v,B.rm,K.Hs,x)
case 0:return B.ccd}},
u(d){var x,w,v=this,u=v.a.c,t=v.biA(u)
if(u.b==="vip_gift"){x=u.w
x=x!=null&&x.length!==0}else x=!1
if(x){x=v.a
w=x.e!=null&&u.w!=x.f}else w=!1
x=v.d
x===$&&A.e()
return new A.ce(A.cl(x,new D.bYi(v,u.Q/1000,w,u,t),new D.auG(u,t,w,null)),null)}}
D.auG.prototype={
u(d){var x,w,v,u,t,s,r,q,p,o,n,m,l=null,k="BeVietnamPro",j=this.c,i=j.b
if(i==="vip_gift")x=C.c0
else x=i==="vip_entrance"?H.hE:B.aX8
i=A.F(14)
w=this.d
v=y.c
u=A.a([w.a,w.b,w.c],v)
t=w.d
s=A.a2(t.j(0.92),C.p,1.4)
r=w.e
q=A.a([new A.aO(0,C.J,r.j(0.34),C.fC,16),B.adF],y.b)
p=A.a([t,r],v)
o=A.a2(C.x.j(0.65),C.p,1)
p=A.B(l,A.bC(A.aM(x,B.aGz,l,l,18),l,l,l),C.k,l,l,new A.x(l,l,o,l,l,new A.aj(C.ab,C.ah,C.l,p,l,l),C.Z),l,34,l,l,l,l,l,34)
o=A.F(999)
n=y.e
o=A.a([A.B(l,A.o(j.d,l,l,l,l,l,A.ak(l,l,w.w,l,l,l,l,l,k,l,l,8.5,l,l,C.cp,l,1.1,!0,l,0.35,l,l,l,l,l,l),l,l,l),C.k,l,l,new A.x(w.r,l,l,o,l,l,C.o),l,l,l,l,B.aTc,l,l,l)],n)
m=j.x
if(m!=null&&m.length!==0)C.d.C(o,A.a([F.b4,new A.bJ(1,C.af,A.o("Ph\xf2ng: "+m,l,1,C.B,l,l,A.ak(l,l,t,l,l,l,l,l,k,l,l,10.2,l,l,C.C,l,l,!0,l,l,l,l,l,l,l,l),l,l,l),l)],n))
j=A.a([p,C.aV,A.ad(A.R(A.a([A.E(o,C.j,l,C.f,C.i,0,l,l),H.cb,A.o(j.c,l,2,C.B,l,l,A.ak(l,l,w.f,l,l,l,l,l,k,l,l,12.2,l,l,C.C,l,1.28,!0,l,l,l,l,l,A.a([new A.dy(r.j(0.65),C.t,8),B.bLr],y.l),l,l),l,l,l)],n),C.A,l,C.f,C.w,0,C.n),1)],n)
if(this.e)C.d.C(j,A.a([C.L,A.B(l,B.c2f,C.k,l,l,new A.x(l,l,l,A.F(999),l,new A.aj(C.au,C.aI,C.l,A.a([t,r],v),l,l),C.o),l,l,l,l,G.zX,l,l,l)],n))
return A.B(l,A.E(j,C.j,l,C.f,C.i,0,l,l),C.k,l,B.acM,new A.x(l,l,s,i,q,new A.aj(C.au,C.aI,C.l,u,l,l),C.o),l,l,l,l,B.aQ8,l,l,1/0)}}
D.Oz.prototype={}
D.aCV.prototype={
aw(a7,a8){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,a0,a1,a2,a3,a4,a5=a8.a,a6=a8.b
if(a5<=4||a6<=4)return
x=this.b
w=-a5*0.25+a5*1.5*C.c.N(x*0.42,1)
v=$.cM9()
u=this.d
t=u.d
s=y.c
v.sS(A.cw(new A.d(w-58,0),new A.d(w+58,0),A.a([t.j(0),C.x.j(0.85),t.j(0)],s),C.dm,C.l,null))
r=a5-14
a7.aV(new A.d(14,0.8),new A.d(r,0.8),v)
q=a6-0.8
a7.aV(new A.d(14,q),new A.d(r,q),v)
v=$.cM7()
v.r=t.j(0.85).gk()
D.bYg(a7,B.bx7,3.2,v)
q=a5-8
D.bYg(a7,new A.d(q,8),3.2,v)
r=a6-8
D.bYg(a7,new A.d(8,r),3.2,v)
D.bYg(a7,new A.d(q,r),3.2,v)
p=12+(a5-24)*C.c.v(1-this.c,0,1)
if(p>13){v=$.cM6()
v.sS(A.cw(new A.d(12,a6),new A.d(p,a6),A.a([u.e,C.x,t],s),C.dm,C.l,null))
s=a6-1.6
a7.aV(new A.d(12,s),new A.d(p,s),v)}for(v=a7.a,o=u.y,t=x*1.4,s=a6+18,n=u.x,m=0;m<18;++m){l=Math.sin((m+11)*12.9898+78.233)*43758.5453
r=Math.floor(l)
k=Math.sin((m+37)*12.9898+78.233)*43758.5453
j=C.c.N(x*(0.24+0.14*(l-r))+(k-Math.floor(k)),1)
if(j<0.14)r=j/0.14
else r=j>0.74?(1-j)/0.26:1
i=C.c.v(r,0,1)
if(i<=0.02)continue
l=Math.sin((m+53)*12.9898+78.233)*43758.5453
r=Math.floor(l)
q=Math.sin(j*5.2+t+m)
k=Math.sin((m+71)*12.9898+78.233)*43758.5453
h=Math.sin(x*(2.6+(k-Math.floor(k)))+m*1.7)
g=(m&1)===0?n:o
f=$.cMa()
f.r=g.j(0.84*i).gk()
J.aA(v.save())
v.translate(a5*(0.04+0.92*(l-r))+q*10.5,-5+j*s)
l=Math.sin((m+89)*12.9898+78.233)*43758.5453
v.rotate((x*(0.9+0.8*(l-Math.floor(l)))+m)*180/3.141592653589793,0,0)
v.scale(3.1*(0.36+0.64*Math.abs(h)),4.6)
r=$.cMb()
e=f.H()
q=r.e
v.drawPath((q==null?r.e=new A.bf(r.gb_().a.snapshot()):q).a,e)
e.delete()
v.restore()}for(t=u.Q,s=a5*0.16,r=a5-20,q=a6*0.62+15,h=x*8.4,u=u.z,m=0;m<36;++m){l=Math.sin((m+113)*12.9898+78.233)*43758.5453
f=Math.floor(l)
k=Math.sin((m+149)*12.9898+78.233)*43758.5453
j=C.c.N(x*(0.4+0.26*(l-f))+(k-Math.floor(k)),1)
i=C.c.v(j<0.16?j/0.16:(1-j)/0.84,0,1)
if(i<=0.02)continue
d=Math.min(52,s)
a0=Math.max(d+24,r)
l=Math.sin((m+173)*12.9898+78.233)*43758.5453
a1=d+(a0-d)*(l-Math.floor(l))+Math.sin(j*6.5+m*1.3)*5.5
l=Math.sin((m+197)*12.9898+78.233)*43758.5453
a2=a6*(0.44+0.14*(l-Math.floor(l)))+j*q
a3=0.45+0.55*Math.sin(h+m*2.3)
if(C.h.N(m,3)===0)o=C.x
else o=(m&1)===0?u:t
f=$.cM8()
f.r=o.j(C.c.v(i*a3*0.94,0,1)).gk()
if(C.h.N(m,4)===0){a4=2.1+1.8*a3
J.aA(v.save())
v.translate(a1,a2)
v.scale(a4,a4)
a4=$.ctP()
e=f.H()
f=a4.e
v.drawPath((f==null?a4.e=new A.bf(a4.gb_().a.snapshot()):f).a,e)
e.delete()
v.restore()}else{e=f.H()
v.drawCircle(a1,a2,0.9+1.1*a3,e)
e.delete()}}},
bW(d){return d.b!==this.b||d.c!==this.c}}
D.aai.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc1())
x.a1$=null
x.a4()},
b7(){this.bi()
this.bh()
this.c2()}}
var z=a.updateTypes(["h0(aK<p,@>)"])
D.bYj.prototype={
$1(d){if(d===C.bh)this.a.a.d.$0()},
$S:15}
D.bYi.prototype={
$2(d,e){var x,w,v,u,t,s,r,q,p=this,o=null,n=p.a,m=n.d
m===$&&A.e()
m=m.x
m===$&&A.e()
x=p.b
w=m*x
v=C.c.v(w/0.55,0,1)
u=C.c.v((x-w)/0.55,0,1)
x=C.b6.ad(v)
t=E.z5.ad(u)
s=C.c.v(Math.min(v,u),0,1)
r=p.c
q=r?new D.bYh(n,p.d):o
n.a.toString
return A.cnZ(A.fN(A.cV(A.aQ(C.fs,new A.M(C.om,A.c8(e,new D.aCV(w,m,p.e,!0,o),!1,o,o,C.a4,!1),o),C.u,!1,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,q,o,o,o,o,o,o,!1,C.H),!r,o),s),!0,new A.d((1-x)*0.22-(1-t)*0.16,0))},
$S:903}
D.bYh.prototype={
$0(){var x,w,v=this.a.a.e
v.toString
x=this.b
w=x.w
w.toString
return v.$2(w,x.x)},
$S:0};(function aliases(){var x=D.aai.prototype
x.aRA=x.l})();(function installTearOffs(){var x=a._static_1
x(D,"cFV","cYh",0)})();(function inheritance(){var x=a.mixinHard,w=a.inheritMany,v=a.inherit
w(A.a7,[D.md,D.h0,D.lH,D.Oz])
w(A.J,[D.YU,D.auG])
v(D.Mf,A.k6)
v(D.Fs,A.a1)
v(D.aai,A.a0)
v(D.aCW,D.aai)
v(D.bYj,A.he)
v(D.bYi,A.kl)
v(D.bYh,A.jo)
v(D.aCV,A.mV)
x(D.aai,A.c4)})()
A.je(b.typeUniverse,JSON.parse('{"YU":{"J":[],"l":[]},"Fs":{"a1":[],"l":[]},"aCW":{"a0":["Fs"]},"auG":{"J":[],"l":[]},"aCV":{"ap":[]},"zd":{"ap":[]}}'))
var y={b:A.O("w<aO>"),c:A.O("w<b>"),l:A.O("w<dy>"),e:A.O("w<l>"),h:A.O("w<z>")};(function constants(){var x=a.makeConstList
B.xp=new A.aL(16,1/0,16,1/0)
B.acM=new A.aL(0,1/0,54,1/0)
B.adF=new A.aO(0,C.J,G.rc,F.fB,12)
B.aih=new A.b(1,1,0.7215686274509804,0.8313725490196079,C.b)
B.H_=new A.b(1,1,0.9647058823529412,0.8784313725490196,C.b)
B.H2=new A.b(1,1,0.9568627450980393,0.8549019607843137,C.b)
B.ajp=new A.b(1,0.10196078431372549,0.06274509803921569,0.03137254901960784,C.b)
B.ak_=new A.b(0.9411764705882353,0.13333333333333333,0.08627450980392157,0.2196078431372549,C.b)
B.xU=new A.b(1,1,0.8470588235294118,0.6431372549019608,C.b)
B.Hw=new A.b(1,0.8392156862745098,0.9176470588235294,1,C.b)
B.xZ=new A.b(1,0.047058823529411764,0.027450980392156862,0.08627450980392157,C.b)
B.HJ=new A.b(1,1,0.9607843137254902,0.7843137254901961,C.b)
B.HL=new A.b(1,1,0.3215686274509804,0.47843137254901963,C.b)
B.HT=new A.b(0.9176470588235294,0.07058823529411765,0.050980392156862744,0.1411764705882353,C.b)
B.yp=new A.b(1,1,0.9647058823529412,0.8941176470588236,C.b)
B.IS=new A.b(1,1,0.8627450980392157,0.5333333333333333,C.b)
B.aEN=new A.b(1,1,0.8392156862745098,0.4392156862745098,C.b)
B.rm=new A.b(1,1,0.9176470588235294,0.7215686274509804,C.b)
B.yM=new A.b(1,1,0.984313725490196,0.9411764705882353,C.b)
B.aGz=new A.b(1,0.11372549019607843,0.07058823529411765,0.023529411764705882,C.b)
B.rX=new A.D(0,4,0,8)
B.aQ8=new A.D(12,9,12,10)
B.t2=new A.D(20,16,20,20)
B.aTc=new A.D(5.5,1.6,5.5,1.6)
B.aX8=new A.ac(62996,"MaterialIcons",!1)
B.hD=new A.ac(63676,"MaterialIcons",!1)
B.Bo=new A.ac(983257,"MaterialIcons",!1)
B.Bs=new A.ac(983705,"MaterialIcons",!1)
B.kE=new A.ac(983706,"MaterialIcons",!1)
B.SZ=x([0,0.28,0.72,1],y.h)
B.ua=x([0,0.38,0.72,1],y.h)
B.RB=x([0,0.28,0.5,0.72,1],y.h)
B.bqF=new D.md("tam_su","T\xe2m s\u1ef1 \u0111\xeam khuya")
B.bqK=new D.md("acoustic","Acoustic / H\xe1t live")
B.bqH=new D.md("bolero","Bolero")
B.bqI=new D.md("nhac_co_phong","Nh\u1ea1c c\u1ed5 phong")
B.bqN=new D.md("chua_lanh","Ch\u1eefa l\xe0nh")
B.bqM=new D.md("ke_chuyen_ma","K\u1ec3 chuy\u1ec7n ma")
B.bqL=new D.md("chill","Chill & Lofi")
B.bqO=new D.md("hoc_bai","H\u1ecdc b\xe0i c\xf9ng nhau")
B.bqJ=new D.md("lgbt","LGBT")
B.bqG=new D.md("khac","Kh\xe1c")
B.p0=x([B.bqF,B.bqK,B.bqH,B.bqI,B.bqN,B.bqM,B.bqL,B.bqO,B.bqJ,B.bqG],A.O("w<md>"))
B.p1=x([0,0.62,1],y.h)
B.TU=x([],A.O("w<h0>"))
B.a10=new A.d(0,1.5)
B.p5=x([0,0.56,1],y.h)
B.bwA={nhaccodien:0,"nh\u1ea1c c\u1ed5 \u0111i\u1ec3n":1,talk:2,talkshow:3,"tr\xf2 chuy\u1ec7n":4,"acoustic/h\xe1t live":5,ballad:6,demnhac:7,"\u0111\xeam nh\u1ea1c":8,radio:9,game:10}
B.buN=new A.aW(B.bwA,["nhac_co_phong","nhac_co_phong","tam_su","tam_su","tam_su","acoustic","bolero","acoustic","acoustic","chill","khac"],A.O("aW<p,p>"))
B.bx7=new A.d(8,8)
B.bAE=new D.Mf(0,"imperialGold")
B.vm=new D.Mf(1,"celestialSakura")
B.bAF=new D.Mf(2,"royalCrimson")
B.bAG=new D.Mf(3,"vipEntrance")
B.bLr=new A.dy(G.ym,C.dA,3)
B.a8i=new A.q(!0,C.T,null,"BeVietnamPro",null,null,13.5,C.C,null,null,null,null,1.2,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.aHR=new A.b(1,0.10588235294117647,0.06274509803921569,0.01568627450980392,C.b)
B.bYm=new A.q(!0,B.aHR,null,"BeVietnamPro",null,null,10,C.cp,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.c2f=new A.a_("V\xe0o ph\xf2ng",null,B.bYm,null,null,null,null,null,null,null,null)
B.apj=new A.b(0.9254901960784314,0.1803921568627451,0.03137254901960784,0.0784313725490196,C.b)
B.aEM=new A.b(0.9490196078431372,0.32941176470588235,0.06274509803921569,0.13333333333333333,C.b)
B.aGk=new A.b(0.9254901960784314,0.14901960784313725,0.027450980392156862,0.07058823529411765,C.b)
B.aw3=new A.b(1,1,0.43137254901960786,0.43137254901960786,C.b)
B.ala=new A.b(1,0.8509803921568627,0.14901960784313725,0.2196078431372549,C.b)
B.ar7=new A.b(1,1,0.596078431372549,0.6823529411764706,C.b)
B.ape=new A.b(1,1,0.6980392156862745,0.43137254901960786,C.b)
B.ccc=new D.Oz(B.apj,B.aEM,B.aGk,F.JO,B.aw3,E.HX,B.ala,B.H2,B.ar7,E.Hj,F.nW,B.ape)
B.arq=new A.b(0.9333333333333333,0.10196078431372549,0.07058823529411765,0.0392156862745098,C.b)
B.ayW=new A.b(0.9568627450980393,0.2196078431372549,0.1411764705882353,0.06274509803921569,C.b)
B.aGI=new A.b(0.9333333333333333,0.09411764705882353,0.06274509803921569,0.0392156862745098,C.b)
B.aBe=new A.b(1,1,0.6588235294117647,0.24313725490196078,C.b)
B.aoi=new A.b(1,1,0.9607843137254902,0.8470588235294118,C.b)
B.az4=new A.b(1,0.8980392156862745,0.6627450980392157,0.19607843137254902,C.b)
B.aD_=new A.b(1,0.10980392156862745,0.06666666666666667,0.01568627450980392,C.b)
B.aFU=new A.b(1,1,0.7607843137254902,0.8392156862745098,C.b)
B.aCM=new A.b(1,1,0.9725490196078431,0.8235294117647058,C.b)
B.ao6=new A.b(1,1,0.788235294117647,0.3607843137254902,C.b)
B.ccd=new D.Oz(B.arq,B.ayW,B.aGI,E.dI,B.aBe,B.aoi,B.az4,B.aD_,B.aFU,H.ec,B.aCM,B.ao6)
B.aEu=new A.b(0.9254901960784314,0.10588235294117647,0.054901960784313725,0.20392156862745098,C.b)
B.arr=new A.b(0.9490196078431372,0.22745098039215686,0.08627450980392157,0.29411764705882354,C.b)
B.aBK=new A.b(0.9254901960784314,0.13725490196078433,0.047058823529411764,0.20392156862745098,C.b)
B.aF2=new A.b(1,1,0.5803921568627451,0.8,C.b)
B.aqZ=new A.b(1,0.8470588235294118,0.2627450980392157,0.5411764705882353,C.b)
B.alT=new A.b(1,1,0.9725490196078431,0.9254901960784314,C.b)
B.aGN=new A.b(1,1,0.7058823529411765,0.8470588235294118,C.b)
B.alO=new A.b(1,1,0.8745098039215686,0.9254901960784314,C.b)
B.avr=new A.b(1,1,0.7137254901960784,0.9019607843137255,C.b)
B.cce=new D.Oz(B.aEu,B.arr,B.aBK,B.IS,B.aF2,B.yp,B.aqZ,B.alT,B.aGN,B.alO,I.y8,B.avr)})();(function lazyInitializers(){var x=a.lazyFinal
x($,"di0","cM9",()=>{var w=A.lb()
w.a=C.K
w.b=C.y
w.c=1.6
return w})
x($,"dhZ","cM7",()=>{var w=A.lb()
w.a=C.K
return w})
x($,"dhY","cM6",()=>{var w=A.lb()
w.a=C.K
w.d=C.Q
w.c=2
return w})
x($,"di1","cMa",()=>A.lb())
x($,"di_","cM8",()=>{var w=A.lb()
w.a=C.K
return w})
x($,"di2","cMb",()=>{var w=A.k0()
w.iW(0,-1)
w.hW(0.86,-0.52,0.74,0.56,0,1)
w.hW(-0.74,0.56,-0.86,-0.52,0,-1)
w.az()
return w})
x($,"di3","ctP",()=>{var w=A.k0()
w.iW(0,-1)
w.kd(0,0,1,0)
w.kd(0,0,0,1)
w.kd(0,0,-1,0)
w.kd(0,0,0,-1)
w.az()
return w})})()};
(a=>{a["OtfcFG5r/mW9XfhdaFMDuFEFe7k="]=a.current})($__dart_deferred_initializers__);