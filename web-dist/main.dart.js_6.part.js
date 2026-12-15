((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
d95(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aMG(d.h(0,"notification")),h=i.gd3(i)?i:d,g=B.fX(A.aMG(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.bmJ[x]
v=A.iR(h.h(0,w))
if(v!=null&&!g.aN(w))g.q(0,w,v)}for(u=C.bt0.ghJ(),u=u.gap(u);u.B();){t=u.gY()
s=A.iR(A.aMG(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d_(t.b,new A.ckj(s))}r=j.a=A.d4h(h,C.biq)
if(r.gaj(r))j.a=A.aMG(g.h(0,"actor"))
u=j.a
if(u.gd3(u)){g.d_("actor",new A.ckk(j))
q=A.iR(j.a.h(0,"id"))
if(q==null)q=A.iR(j.a.h(0,"userId"))
if(q!=null)g.d_("actorId",new A.ckl(q))}u=A.iR(h.h(0,"type"))
if(u==null)u=A.iR(h.h(0,"event"))
if(u==null)u=A.iR(h.h(0,"kind"))
if(u==null)u=A.iR(h.h(0,"notificationType"))
if(u==null)u=A.iR(g.h(0,"type"))
p=A.d9f(u==null?A.iR(g.h(0,"event")):u)
u=A.iR(j.a.h(0,k))
if(u==null)u=A.iR(j.a.h(0,"name"))
o=u==null?A.iR(j.a.h(0,"username")):u
if(o==null)o=A.iR(g.h(0,k))
u=A.iR(h.h(0,"title"))
n=u==null?A.iR(h.h(0,"heading")):u
if(n==null)n=A.d7g(p,o)
u=A.iR(h.h(0,"body"))
if(u==null)u=A.iR(h.h(0,"message"))
if(u==null)u=A.iR(h.h(0,"text"))
m=u==null?A.iR(h.h(0,"content")):u
if(m==null)m=A.d7f(p,o)
u=A.cqW(h.h(0,"createdAt"))
if(u==null)u=A.cqW(h.h(0,"created_at"))
l=u==null?A.cqW(h.h(0,"timestamp")):u
if(l==null)l=new B.b7(Date.now(),0,!1)
u=A.iR(h.h(0,"id"))
if(u==null)u=A.iR(h.h(0,"notificationId"))
s=u==null?A.iR(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kR(u)
if(!(t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1"))){u=h.h(0,"isRead")
t=J.kR(u)
u=t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1")}else u=!0
return new B.kU(s,p,n,m,g,u,l)},
d9f(d){var x,w="like",v="comment",u="room_live",t=D.e.P(d==null?"":d)
t=B.kd(t.toLowerCase(),":","_")
t=B.kd(t,"-","_")
x=B.kd(t," ","_")
if(x.length===0)return"system"
switch(x){case"new_follower":case"user_follow":case"followed":case"follow_new":return"follow"
case"post_like":case"like_post":case"liked":return w
case"post_comment":case"comment_post":case"commented":return v
case"room_started":case"stream_started":case"live_started":case"live":case"room_live":return u
case"gift_received":case"gift_sent":return"gift"
case"seat_requested":case"seat_invite":case"seat_invited":case"seat":return"seat_request"
case"admin_warning":case"warning":return"warning"
case"report_resolved":case"report_new":return"report"
case"banned":case"ban":case"unban":return"admin"
case"new_notification":return"system"
default:if(D.e.bR(x,"follow_"))return"follow"
if(D.e.bR(x,w))return w
if(D.e.bR(x,v))return v
if(D.e.bR(x,"room_")||D.e.A(x,"live"))return u
return x}},
d7g(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
switch(d){case"follow":return w+" \u0111\xe3 theo d\xf5i b\u1ea1n"
case"like":return w+" \u0111\xe3 th\xedch b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n"
case"comment":return w+" \u0111\xe3 b\xecnh lu\u1eadn b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n"
case"room_live":return w+" v\u1eeba m\u1edf ph\xf2ng Live"
case"gift":return w+" \u0111\xe3 t\u1eb7ng qu\xe0 cho b\u1ea1n"
case"seat_request":return w+" xin l\xean gh\u1ebf mic"
case"report":return"B\xe1o c\xe1o c\u1ee7a b\u1ea1n \u0111\xe3 \u0111\u01b0\u1ee3c x\u1eed l\xfd"
case"warning":return"C\u1ea3nh b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb"
case"admin":return"Th\xf4ng b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb"
default:return"Th\xf4ng b\xe1o m\u1edbi"}},
d7f(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
switch(d){case"follow":return w+" b\u1eaft \u0111\u1ea7u theo d\xf5i b\u1ea1n."
case"like":return w+" \u0111\xe3 th\u1ea3 tim b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n."
case"comment":return w+" v\u1eeba \u0111\u1ec3 l\u1ea1i b\xecnh lu\u1eadn cho b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n."
case"room_live":return w+" \u0111ang ph\xe1t s\xf3ng. Nh\u1ea5n \u0111\u1ec3 v\xe0o ph\xf2ng Live."
case"gift":return w+" v\u1eeba g\u1eedi t\u1eb7ng b\u1ea1n m\u1ed9t m\xf3n qu\xe0."
case"seat_request":return w+" mu\u1ed1n l\xean gh\u1ebf mic trong ph\xf2ng c\u1ee7a b\u1ea1n."
case"report":return"Ban qu\u1ea3n tr\u1ecb \u0111\xe3 xem x\xe9t b\xe1o c\xe1o c\u1ee7a b\u1ea1n."
case"warning":return"B\u1ea1n v\u1eeba nh\u1eadn m\u1ed9t c\u1ea3nh b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb DNK Radio."
case"admin":return"B\u1ea1n c\xf3 m\u1ed9t c\u1eadp nh\u1eadt m\u1edbi t\u1eeb Ban qu\u1ea3n tr\u1ecb."
default:return"Nh\u1ea5n \u0111\u1ec3 xem chi ti\u1ebft."}},
aMG(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cY(0,new A.cgg(),y.N,y.z)
return B.C(y.N,y.z)},
d4h(d,e){var x,w
for(x=0;x<4;++x){w=A.aMG(d.h(0,e[x]))
if(w.gd3(w))return w}return B.C(y.N,y.z)},
iR(d){var x
if(typeof d=="string"){x=D.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
cqW(d){var x,w,v
if(d==null)return null
if(d instanceof B.b7)return d
if(typeof d=="number")return new B.b7(B.hN(D.c.ag(d),0,!0),0,!0).jC()
x=B.m(d)
w=B.dA(x,null)
if(w!=null&&x.length>=10)return new B.b7(B.hN(w,0,!0),0,!0).jC()
v=B.mX(x)
return v==null?null:v.jC()},
ckj:function ckj(d){this.a=d},
ckk:function ckk(d){this.a=d},
ckl:function ckl(d){this.a=d},
cgg:function cgg(){},
cyL(d,e){var x,w=$.XP,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a7J()
v=B.a([],y.d)
x=new A.XO(d,e,d.e,v,C.C0,$.ao())
x.bcc()
return $.XP=x},
cW1(){var x=$.XP
$.XP=null
if(x==null||x.as)return
x.a7J()
x.e=C.C0
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
XO:function XO(d,e,f,g,h,i){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=0
_.r=null
_.w=!1
_.x=!0
_.at=_.as=_.z=_.y=!1
_.ax=null
_.cx$=0
_.cy$=i
_.dx$=_.db$=0},
bcZ:function bcZ(){},
bd_:function bd_(d){this.a=d},
bd9:function bd9(d){this.a=d},
bda:function bda(){},
bdd:function bdd(){},
bdc:function bdc(){},
bdb:function bdb(){},
bd1:function bd1(d){this.a=d},
bd2:function bd2(){},
bd3:function bd3(){},
bd6:function bd6(d){this.a=d},
bd7:function bd7(){},
bd8:function bd8(){},
bd4:function bd4(){},
bd5:function bd5(){},
bd0:function bd0(){},
aCa:function aCa(){},
w3:function w3(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aDW:function aDW(d,e){var _=this
_.d=$
_.bM$=d
_.a1$=e
_.c=_.a=null},
aAQ:function aAQ(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
aao:function aao(){},
bnE(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a_z(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a7A:function a7A(d,e){this.a=d
this.b=e},
c8_:function c8_(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
_.as=p
_.at=q
_.ax=r
_.ay=s
_.ch=t
_.CW=u
_.cx=v
_.cy=w
_.db=x
_.dx=a0
_.dy=a1
_.fr=a2
_.fx=a3
_.fy=a4
_.go=a5
_.id=a6
_.k1=a7
_.k2=a8
_.k3=a9
_.k4=b0
_.ok=b1
_.p1=b2
_.p2=b3
_.p3=b4
_.p4=b5
_.R8=b6
_.RG=b7
_.rx=b8
_.ry=b9
_.to=c0},
a_z:function a_z(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
_.c=d
_.e=e
_.f=f
_.w=g
_.x=h
_.y=i
_.z=j
_.as=k
_.ax=l
_.dx=m
_.fr=n
_.fy=o
_.k4=p
_.ok=q
_.a=r},
aHY:function aHY(d,e){var _=this
_.f=_.e=_.d=null
_.aQ$=d
_.aq$=e
_.c=_.a=null},
aMe:function aMe(){},
cip(d,e,f,g,h){return d==null?null:d.i_(new B.H(f,h,g,e))},
beh:function beh(d){this.a=d},
ao2:function ao2(){},
bif:function bif(d,e,f){this.a=d
this.b=e
this.c=f},
Zt:function Zt(){},
cpb:function cpb(d){this.a=d},
aFk:function aFk(){},
aFl:function aFl(){},
apG:function apG(){},
a_D:function a_D(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
a3U:function a3U(d,e){this.c=d
this.a=e},
a3V:function a3V(){this.c=this.a=this.d=null},
aI5:function aI5(d,e,f){var _=this
_.p1=d
_.c=_.b=_.a=_.CW=_.ay=_.p2=null
_.d=$
_.e=e
_.r=_.f=null
_.w=f
_.z=_.y=null
_.Q=!1
_.as=!0
_.at=!1},
c80:function c80(d,e,f){this.a=d
this.b=e
this.c=f},
QB:function QB(){},
a6M:function a6M(){},
aI7:function aI7(d,e,f){this.c=d
this.d=e
this.a=f},
aFm:function aFm(d,e,f,g){var _=this
_.AL$=d
_.y1=$
_.y2=!0
_.bq=0
_.bP=!1
_.G=e
_.L$=f
_.b=_.dy=null
_.c=0
_.y=_.d=null
_.z=!0
_.Q=null
_.as=!1
_.at=null
_.ay=$
_.ch=g
_.CW=!1
_.cx=$
_.cy=!0
_.db=!1
_.dx=$},
aM3:function aM3(){},
apF(d,e){return new E.a_C(new E.tK(d,e,!0,!0,!0,0,E.Ru(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.XO.prototype={
bcc(){var x,w,v=this
v.at=!1
$.apg.F(0,A.cH2())
x=v.d
w=v.b
x.push(w.c_("notification:new").rD(v.gbDh(),new A.bcZ()))
x.push(w.gRt().aX(new A.bd_(v)))
$.au.bS$.push(v)
v.iX(!0)},
rj(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.fc)x.iX(!0)},
bDi(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.d95(d)
w=B.a([x],y.e)
t=r.e
J.ij(w,new B.ar(t,new A.bd9(x),B.ai(t).i("ar<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cux(w,0,200)
r.f=new B.ar(w,new A.bda(),B.eT(w).i("ar<1>")).gR(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.I(s)
u=B.bv(s)
B.e_().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
iX(d){return this.bJy(d)},
afq(){return this.iX(!1)},
bJy(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$iX=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||s.at){x=1
break}o=s.c
n=!1
if(o!=null)if(o.length!==0){n=s.a.e
n=(n==null?"":n).length===0||n!==o}if(n){x=1
break}if(!d){s.x=s.e.length===0
s.ax=null
s.a_()}u=4
x=7
return B.c(s.a.bGr(30),$async$iX)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.ar(n,new A.bdd(),B.ai(n).i("ar<1>")).gR(0)
s.x=!1
s.ax=null
s.a_()
u=2
x=6
break
case 4:u=3
k=t.pop()
n=B.I(k)
if(n instanceof B.aE){q=n
if(s.as){x=1
break}s.x=!1
s.ax=q
s.a_()}else{p=n
if(s.as){x=1
break}s.x=!1
s.ax=p
s.a_()}x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$iX,w)},
a04(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a04=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.ON(s.r,30),$async$a04)
case 7:r=e
if(s.as){x=1
break}p=B.X(s.e,y.I)
q=p
J.ij(q,r.a)
s.e=q
s.r=r.b
q=r.b
s.w=q!=null&&q.length!==0
s.y=!1
s.a_()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(s.as){x=1
break}s.y=!1
s.a_()
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a04,w)},
FV(d){return this.bFS(d)},
bFS(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$FV=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.Q)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kU(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.ar(q,new A.bdc(),y._).gR(0)
s.a_()
u=4
x=7
return B.c(s.a.bFP(B.a([n],y.s)),$async$FV)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.I(i)
B.e_().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$FV,w)},
a08(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a08=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.Q)(o),++m){l=o[m]
p.push(new B.kU(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.c(r.a.bFO(!0),$async$a08)
case 7:$.nH().abl()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.ar(p,new A.bdb(),B.eT(p).i("ar<1>")).gR(0)}throw j
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a08,w)},
Zb(d){return this.bAa(d)},
bAa(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zb=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.ai(q).i("ar<1>")
p=B.X(new B.ar(q,new A.bd1(d),p),p.i("S.E"))
s.e=p
s.f=new B.ar(p,new A.bd2(),B.ai(p).i("ar<1>")).gR(0)
s.a_()
u=4
x=7
return B.c(s.a.eH("DELETE","/api/v1/notifications/"+d.a),$async$Zb)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.bd3(),B.eT(p).i("ar<1>")).gR(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zb,w)},
Zd(d){return this.bAb(d)},
bAb(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zd=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.ai(q).i("ar<1>")
p=B.X(new B.ar(q,new A.bd6(d),p),p.i("S.E"))
s.e=p
s.f=new B.ar(p,new A.bd7(),B.ai(p).i("ar<1>")).gR(0)
s.a_()
u=4
p=B.X(d,B.v(d).c)
x=7
return B.c(s.a.bA8(p),$async$Zd)
case 7:if(s.f===0)$.nH().abl()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.bd8(),B.eT(p).i("ar<1>")).gR(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zd,w)},
Zc(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$Zc=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.ai(p).i("ar<1>")
o=B.X(new B.ar(p,new A.bd4(),o),o.i("S.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bA9(!0),$async$Zc)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.bd5(),B.eT(o).i("ar<1>")).gR(0)}throw m
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zc,w)},
Z9(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$Z9=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.C0
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bA7(!0),$async$Z9)
case 7:$.nH().abl()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.bd0(),B.eT(o).i("ar<1>")).gR(0)}throw n
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Z9,w)},
a7J(){var x,w,v
this.at=!0
$.apg.K(0,A.cH2())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.Q)(x),++v)x[v].W()
D.d.a0(x)
$.au.kD(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a7J()
if($.XP===x)$.XP=null
x.eT()}}
A.aCa.prototype={}
A.w3.prototype={
Z(){return new A.aDW(null,null)}}
A.aDW.prototype={
geF(){var x,w=this,v=w.d
if(v===$){x=B.bt(null,C.aOn,null,1,null,w)
w.d!==$&&B.as()
w.d=x
v=x}return v},
a8(){this.af()
this.a.toString
this.geF().kE(!0)},
bI(){this.cS()
this.u0()},
aP(d){this.b4(d)
this.a.toString},
u0(){var x,w,v=this,u=v.c
u.toString
x=B.jJ(u)
v.a.toString
if(x){u=v.geF()
w=u.r
if(w!=null&&w.a!=null)u.aJ()}else{u=v.geF()
w=u.r
if(!(w!=null&&w.a!=null))u.kE(!0)}},
l(){this.geF().l()
this.aRG()},
u(d){var x=null,w=this.a.c,v=w*2.4,u=B.jJ(d),t=u?x:this.geF()
return new B.ce(B.aC(B.c8(x,x,!1,x,new A.aAQ(t,w,this.a.d,t),D.a4,!1),v,v),x)}}
A.aAQ.prototype={
aw(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.e()
x=s}if(x==null)x=1
w=new B.d(e.a*0.5,e.b*0.5)
v=e.geL()*0.5
$.L()
s=B.r()
u=this.d
s.sS(new B.d_(D.z,0.5,D.l,t,0,B.a([u.j(0.24+0.3*x),u.j(0)],y.O),t,t).aK(B.cx(w,v)))
d.ac(w,v,s)
s=B.r()
s.r=u.gk()
d.ac(w,this.c*0.5*(0.92+0.08*x),s)},
bW(d){return d.c!==this.c||!d.d.p(0,this.d)||d.b!=this.b}}
A.aao.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc1())
x.a1$=null
x.a4()},
b7(){this.bi()
this.bh()
this.c2()}}
A.a7A.prototype={
O(){return"_SliverAppVariant."+this.b}}
A.c8_.prototype={
gOF(){return this.dx},
gxu(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
ayP(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gxu()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gxu()-x
v=u}t=o.p3
A:{if(C.aa5===t){u=o.c
break A}if(C.cfc===t||C.cfd===t){u=v?1:0
u=B.Jt(o.c,F.z6,D.e_,u)
break A}u=n}s=o.gxu()
r=Math.max(x,o.gxu()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bK(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a6,n):p
p=v?o.w:0
return B.cwX(E.fF(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
HF(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.p(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cF(this)+"(topPadding: "+D.c.aS(this.dy,1)+", bottomHeight: "+D.c.aS(this.k4,1)+", ...)"},
ga3A(){return this.ry},
ga3n(){return this.to}}
A.a_z.prototype={
Z(){return new A.aHY(null,null)}}
A.aHY.prototype={
btp(){this.a.toString
var x=this.d=null
this.f=D.oV.nX(!1,!1)?C.bAD:x},
btr(){this.a.toString
this.e=null},
a8(){this.af()
this.btp()
this.btr()},
aP(d){this.b4(d)
this.a.toString},
u(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aF(a2,D.c3,a0).w.r.b
w=e.a
v=w.k4
u=v+a1+x
switch(0){case 0:t=w.fr
s=w.w
break}v=w.c
r=w.e
q=w.f
p=w.x
o=w.y
n=w.z
m=w.as
l=w.ax
k=w.dx
j=e.d
i=e.e
h=e.f
g=w.k4
w=w.ok
a0=B.aF(a2,d,a0).w
e.a.toString
f=p==null?d:p.d.b
if(f==null)f=0
return B.alB(new A.a_D(new A.c8_(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.aa5,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aMe.prototype={
b7(){this.bi()
this.bh()
this.hl()},
l(){var x=this,w=x.aq$
if(w!=null)w.M(x.gh6())
x.aq$=null
x.a4()}}
A.beh.prototype={}
A.ao2.prototype={
gMw(){var x,w=this
if(w.L$==null)return 0
switch(B.cE(y.S.a(B.a6.prototype.gam.call(w)).a).a){case 1:x=w.L$.gI().b
break
case 0:x=w.L$.gI().a
break
default:x=null}return x},
aGb(d,e){},
ar(){this.y2=!0
this.a3N()},
bF6(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bq!==u||v.bP!==f){v.Od(new A.bif(v,u,f),y.S)
v.bq=u
v.bP=f
v.y2=!1}x=v.G!=null&&y.S.a(B.a6.prototype.gam.call(v)).d===0?0+Math.abs(y.S.a(B.a6.prototype.gam.call(v)).f):0
w=v.L$
if(w!=null)w.e4(y.S.a(B.a6.prototype.gam.call(v)).bvU(Math.max(v.gOF(),e-u)+x),!0)
v.y1=x},
pI(d){return this.aO4(d)},
O0(d,e,f){var x=this.L$
if(x!=null)return this.adx(B.aRk(d),x,e,f)
return!1},
h_(d,e){this.aye(y.x.a(d),e)},
aw(d,e){var x,w,v=this
if(v.L$!=null&&v.dy.w){x=y.S
switch(B.pV(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=v.dy.c
w=v.L$
w.toString
w=new B.d(0,x-v.pI(w)-v.gMw())
x=w
break
case 3:x=v.dy.c
w=v.L$
w.toString
w=new B.d(x-v.pI(w)-v.gMw(),0)
x=w
break
case 1:x=v.L$
x.toString
x=new B.d(v.pI(x),0)
break
case 2:x=v.L$
x.toString
x=new B.d(0,v.pI(x))
break
default:x=null}e=e.a9(0,x)
x=v.L$
x.toString
d.fm(x,e)}},
hn(d){this.kL(d)
d.Mc(D.a69)}}
A.Zt.prototype={
dg(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a6.prototype.gam.call(q)),o=q.AL$.e
o.toString
x=y.A
w=x.a(o).c.gxu()
o=p.f
v=p.d
q.bF6(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.aa(w-v,0,u)
s=q.G!=null?Math.abs(o):0
v=Math.min(q.gMw(),u)
r=q.AL$.e
r.toString
r=x.a(r).c.gOF()
x=t>0?-p.z+t:t
q.dy=E.mt(x,!0,null,t,w+s,r,v,o,w,null)},
pI(d){return 0},
i5(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cI(v)
w=B.hR(x,g==null?e.gnQ():g)}else w=g
x=y.S
switch(B.pV(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=A.cip(w,v.gMw(),-1/0,1/0,-1/0)
break
case 3:x=A.cip(w,1/0,-1/0,v.gMw(),-1/0)
break
case 1:x=A.cip(w,1/0,0,1/0,-1/0)
break
case 2:x=A.cip(w,1/0,-1/0,1/0,0)
break
default:x=null}v.HT(d,v,f,x)},
yp(){return this.i5(D.cd,null,D.a3,null)},
ti(d){return this.i5(D.cd,null,D.a3,d)},
vy(d,e,f){return this.i5(d,null,e,f)},
tj(d,e){return this.i5(D.cd,d,D.a3,e)}}
A.aFk.prototype={
ba(d){var x
this.h3(d)
x=this.L$
if(x!=null)x.ba(d)},
b1(){this.fV()
var x=this.L$
if(x!=null)x.b1()}}
A.aFl.prototype={}
A.apG.prototype={
ga3A(){return null},
ga3n(){return null}}
A.a_D.prototype={
u(d){return new A.aI7(this.c,!1,null)}}
A.a3U.prototype={
Z(){return new A.a3V()}}
A.a3V.prototype={
bI(){var x,w=this
w.cS()
x=w.d
if(x!=null)x.dy.M(w.ga78())
x=w.c
x.toString
x=B.mr(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.aa(w.ga78())},
l(){var x=this.d
if(x!=null)x.dy.M(this.ga78())
this.a4()},
b9k(){var x,w=this.c.AM(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.ai=v.k4
if(!x){v=w.fc
if(v!=null)v.aJ()}}else if(w!=null)w.bNx(v.k4)},
u(d){return this.a.c}}
A.aI5.prototype={
gaH(){return y.j.a(B.cs.prototype.gaH.call(this))},
ir(d,e){this.vE(d,e)
y.j.a(B.cs.prototype.gaH.call(this)).AL$=this},
qm(){y.j.a(B.cs.prototype.gaH.call(this)).AL$=null
this.a3O()},
fi(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.tr(d)
x=d.c
w=t.c
if(x!==w)t=B.N(x)!==B.N(w)||x.HF(w)
else t=!1
if(t){v=y.j.a(B.cs.prototype.gaH.call(u))
u.auW(x,v.bq,v.bP)
v.ar()}},
mW(){this.RS()
y.j.a(B.cs.prototype.gaH.call(this)).ar()},
auW(d,e,f){var x=this,w=d.ayP(x,e,f),v=x.p2
x.p2=x.hO(v,x.p1?new A.a3U(w,null):w,null)},
bpV(d,e){this.f.EF(this,new A.c80(this,d,e))},
m_(d){this.p2=null
this.n7(d)},
nJ(d,e){y.j.a(B.cs.prototype.gaH.call(this)).sck(d)},
nP(d,e,f){},
oR(d,e){y.j.a(B.cs.prototype.gaH.call(this)).sck(null)},
dO(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.QB.prototype={
e8(){return new A.aI5(this.d,this,D.bR)}}
A.a6M.prototype={
gOF(){var x=this.AL$.e
x.toString
return y.A.a(x).c.gOF()},
gxu(){var x=this.AL$.e
x.toString
return y.A.a(x).c.gxu()},
aGb(d,e){this.AL$.bpV(d,e)}}
A.aI7.prototype={
bG(d){var x=this.c,w=x.ga3A()
x.ga3n()
w=new A.aFm(null,w,null,B.be(y.v))
w.bz()
w.sck(null)
return w},
bT(d,e){var x=this.c
e.G=x.ga3A()
x.ga3n()}}
A.aFm.prototype={}
A.aM3.prototype={}
var z=a.updateTypes(["~()","~(aK<p,@>)","~(ow)","~({curve:iE,descendant:a6?,duration:aR,rect:H?})"])
A.ckj.prototype={
$0(){return this.a},
$S:42}
A.ckk.prototype={
$0(){return this.a.a},
$S:65}
A.ckl.prototype={
$0(){return this.a},
$S:42}
A.cgg.prototype={
$2(d,e){return new B.aX(B.m(d),e,y.t)},
$S:6}
A.bcZ.prototype={
$1(d){return B.e_().$1("notification socket: "+B.m(d))},
$S:122}
A.bd_.prototype={
$1(d){var x,w=!1
if(d===D.cx){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.iX(!0)},
$S:267}
A.bd9.prototype={
$1(d){return d.a!==this.a.a},
$S:46}
A.bda.prototype={
$1(d){return!d.f},
$S:46}
A.bdd.prototype={
$1(d){return!d.f},
$S:46}
A.bdc.prototype={
$1(d){return!d.f},
$S:46}
A.bdb.prototype={
$1(d){return!d.f},
$S:46}
A.bd1.prototype={
$1(d){return d.a!==this.a.a},
$S:46}
A.bd2.prototype={
$1(d){return!d.f},
$S:46}
A.bd3.prototype={
$1(d){return!d.f},
$S:46}
A.bd6.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:46}
A.bd7.prototype={
$1(d){return!d.f},
$S:46}
A.bd8.prototype={
$1(d){return!d.f},
$S:46}
A.bd4.prototype={
$1(d){return!d.f},
$S:46}
A.bd5.prototype={
$1(d){return!d.f},
$S:46}
A.bd0.prototype={
$1(d){return!d.f},
$S:46}
A.bif.prototype={
$1(d){this.a.aGb(this.b,this.c)},
$S:z+2}
A.cpb.prototype={
$0(){var x=this.a,w=x.U,v=x.cB
v===$&&B.e()
v=v.b.ad(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cB
x.U=w.b.ad(w.a.gk())
x.y2=!0
x.a3N()},
$S:0}
A.c80.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.auW(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.aao.prototype
x.aRG=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cH2","cW1",0)
var t
w(t=A.XO.prototype,"gbDh","bDi",1)
v(t,"ge9","l",0)
u(A.Zt.prototype,"gvx",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["i5","yp","ti","vy","tj"],3,0,0)
v(A.a3V.prototype,"ga78","b9k",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.jo,[A.ckj,A.ckk,A.ckl,A.cpb,A.c80])
u(A.cgg,B.kl)
u(A.aCa,B.il)
u(A.XO,A.aCa)
v(B.he,[A.bcZ,A.bd_,A.bd9,A.bda,A.bdd,A.bdc,A.bdb,A.bd1,A.bd2,A.bd3,A.bd6,A.bd7,A.bd8,A.bd4,A.bd5,A.bd0,A.bif])
v(B.a1,[A.w3,A.a_z,A.a3U])
v(B.a0,[A.aao,A.aMe,A.a3V])
u(A.aDW,A.aao)
u(A.aAQ,B.mV)
u(A.a7A,B.k6)
v(B.a7,[A.apG,A.beh,A.a6M])
u(A.c8_,A.apG)
u(A.aHY,A.aMe)
u(A.aFk,E.ek)
u(A.aFl,A.aFk)
u(A.ao2,A.aFl)
u(A.Zt,A.ao2)
u(A.a_D,B.J)
u(A.aI5,B.cs)
u(A.QB,B.bh)
u(A.aI7,A.QB)
u(A.aM3,A.Zt)
u(A.aFm,A.aM3)
x(A.aCa,B.eQ)
w(A.aao,B.c4)
w(A.aMe,B.fD)
w(A.aFk,B.bQ)
x(A.aFl,E.Zs)
x(A.aM3,A.a6M)})()
B.je(b.typeUniverse,JSON.parse('{"XO":{"ap":[],"eQ":[]},"w3":{"a1":[],"l":[]},"aDW":{"a0":["w3"]},"aAQ":{"ap":[]},"a_z":{"a1":[],"l":[]},"aHY":{"a0":["a_z"]},"cXR":{"ek":[],"bQ":["a8"],"a6":[],"bm":[]},"ao2":{"ek":[],"bQ":["a8"],"a6":[],"bm":[]},"Zt":{"ek":[],"bQ":["a8"],"a6":[],"bm":[]},"a3U":{"a1":[],"l":[]},"a_D":{"J":[],"l":[]},"a3V":{"a0":["a3U"]},"aI5":{"cs":[],"c9":[],"A":[]},"QB":{"bh":[],"l":[]},"aI7":{"QB":[],"bh":[],"l":[]},"aFm":{"a6M":[],"ek":[],"bQ":["a8"],"a6":[],"bm":[]}}'))
var y=(function rtii(){var x=B.O
return{I:x("kU"),v:x("hw"),e:x("w<kU>"),O:x("w<b>"),d:x("w<jz<@>>"),s:x("w<p>"),t:x("aX<p,@>"),P:x("aK<p,@>"),f:x("aK<@,@>"),w:x("hD"),x:x("a8"),y:x("cXR"),S:x("ow"),N:x("p"),_:x("ar<kU>"),j:x("a6M"),A:x("QB"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a6j=new G.cO(54,54,27,null)
C.aOn=new B.aR(115e4)
C.Mi=new B.D(14,10,14,0)
C.My=new B.D(16,6,16,0)
C.aRu=new B.D(16,8,16,6)
C.aSo=new B.D(9,4.5,9,4.5)
C.aSD=new B.D(5,0,5,0)
C.aWJ=new B.ac(61974,"MaterialIcons",!1)
C.oJ=new B.ac(61495,"MaterialIcons",!1)
C.O6=new B.ac(63024,"MaterialIcons",!1)
C.aXj=new B.ac(63268,"MaterialIcons",!1)
C.tK=new B.ac(983079,"MaterialIcons",!1)
C.Oo=new B.ac(983082,"MaterialIcons",!1)
C.Oc=new B.ac(63239,"MaterialIcons",!1)
C.biq=x(["actor","fromUser","user","sender"],y.s)
C.C0=x([],y.e)
C.bmJ=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bwu={room:0,post:1}
C.bt0=new B.aW(C.bwu,["roomId","postId"],B.O("aW<p,p>"))
C.aPR=new B.D(11,11,11,11)
C.bAD=new A.beh(1/0)
C.a6W=new B.bD(3.5,null,null,null)
C.pS=new B.bD(4.5,null,null,null)
C.aa5=new A.a7A(0,"small")
C.cfc=new A.a7A(1,"medium")
C.cfd=new A.a7A(2,"large")})();(function staticFields(){$.XP=null})()};
(a=>{a["UbqD9YnPXPrdokP6saQYwsMucf8="]=a.current})($__dart_deferred_initializers__);