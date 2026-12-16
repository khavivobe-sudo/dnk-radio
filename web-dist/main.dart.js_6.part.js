((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
daK(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aN4(d.h(0,"notification")),h=i.gd6(i)?i:d,g=B.h1(A.aN4(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.brc[x]
v=A.iU(h.h(0,w))
if(v!=null&&!g.aO(w))g.q(0,w,v)}for(u=C.bxB.ghL(),u=u.gap(u);u.B();){t=u.gX()
s=A.iU(A.aN4(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d2(t.b,new A.clH(s))}r=j.a=A.d5X(h,C.bmM)
if(r.gae(r))j.a=A.aN4(g.h(0,"actor"))
u=j.a
if(u.gd6(u)){g.d2("actor",new A.clI(j))
q=A.iU(j.a.h(0,"id"))
if(q==null)q=A.iU(j.a.h(0,"userId"))
if(q!=null)g.d2("actorId",new A.clJ(q))}u=A.iU(h.h(0,"type"))
if(u==null)u=A.iU(h.h(0,"event"))
if(u==null)u=A.iU(h.h(0,"kind"))
if(u==null)u=A.iU(h.h(0,"notificationType"))
if(u==null)u=A.iU(g.h(0,"type"))
p=A.daU(u==null?A.iU(g.h(0,"event")):u)
u=A.iU(j.a.h(0,k))
if(u==null)u=A.iU(j.a.h(0,"name"))
o=u==null?A.iU(j.a.h(0,"username")):u
if(o==null)o=A.iU(g.h(0,k))
u=A.iU(h.h(0,"title"))
n=u==null?A.iU(h.h(0,"heading")):u
if(n==null)n=A.d8V(p,o)
u=A.iU(h.h(0,"body"))
if(u==null)u=A.iU(h.h(0,"message"))
if(u==null)u=A.iU(h.h(0,"text"))
m=u==null?A.iU(h.h(0,"content")):u
if(m==null)m=A.d8U(p,o)
u=A.cso(h.h(0,"createdAt"))
if(u==null)u=A.cso(h.h(0,"created_at"))
l=u==null?A.cso(h.h(0,"timestamp")):u
if(l==null)l=new B.b6(Date.now(),0,!1)
u=A.iU(h.h(0,"id"))
if(u==null)u=A.iU(h.h(0,"notificationId"))
s=u==null?A.iU(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kU(u)
if(!(t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1"))){u=h.h(0,"isRead")
t=J.kU(u)
u=t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1")}else u=!0
return new B.kY(s,p,n,m,g,u,l)},
daU(d){var x,w="like",v="comment",u="room_live",t=D.e.P(d==null?"":d)
t=B.ki(t.toLowerCase(),":","_")
t=B.ki(t,"-","_")
x=B.ki(t," ","_")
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
default:if(D.e.bT(x,"follow_"))return"follow"
if(D.e.bT(x,w))return w
if(D.e.bT(x,v))return v
if(D.e.bT(x,"room_")||D.e.A(x,"live"))return u
return x}},
d8V(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
d8U(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aN4(d){if(y.P.b(d))return d
if(y.f.b(d))return d.d0(0,new A.chE(),y.N,y.z)
return B.C(y.N,y.z)},
d5X(d,e){var x,w
for(x=0;x<4;++x){w=A.aN4(d.h(0,e[x]))
if(w.gd6(w))return w}return B.C(y.N,y.z)},
iU(d){var x
if(typeof d=="string"){x=D.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
cso(d){var x,w,v
if(d==null)return null
if(d instanceof B.b6)return d
if(typeof d=="number")return new B.b6(B.hR(D.c.ai(d),0,!0),0,!0).jF()
x=B.m(d)
w=B.dC(x,null)
if(w!=null&&x.length>=10)return new B.b6(B.hR(w,0,!0),0,!0).jF()
v=B.mY(x)
return v==null?null:v.jF()},
clH:function clH(d){this.a=d},
clI:function clI(d){this.a=d},
clJ:function clJ(d){this.a=d},
chE:function chE(){},
cAf(d,e){var x,w=$.Yc,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a7X()
v=B.a([],y.d)
x=new A.Yb(d,e,d.e,v,C.Ch,$.ap())
x.bcC()
return $.Yc=x},
cXD(){var x=$.Yc
$.Yc=null
if(x==null||x.as)return
x.a7X()
x.e=C.Ch
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
Yb:function Yb(d,e,f,g,h,i){var _=this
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
bdJ:function bdJ(){},
bdK:function bdK(d){this.a=d},
bdU:function bdU(d){this.a=d},
bdV:function bdV(){},
bdY:function bdY(){},
bdX:function bdX(){},
bdW:function bdW(){},
bdM:function bdM(d){this.a=d},
bdN:function bdN(){},
bdO:function bdO(){},
bdR:function bdR(d){this.a=d},
bdS:function bdS(){},
bdT:function bdT(){},
bdP:function bdP(){},
bdQ:function bdQ(){},
bdL:function bdL(){},
aCz:function aCz(){},
wa:function wa(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aEk:function aEk(d,e){var _=this
_.d=$
_.bP$=d
_.a1$=e
_.c=_.a=null},
aBe:function aBe(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
aaH:function aaH(){},
bos(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a_X(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a7T:function a7T(d,e){this.a=d
this.b=e},
c9j:function c9j(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
a_X:function a_X(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
aIm:function aIm(d,e){var _=this
_.f=_.e=_.d=null
_.aQ$=d
_.ar$=e
_.c=_.a=null},
aMD:function aMD(){},
cjN(d,e,f,g,h){return d==null?null:d.i3(new B.E(f,h,g,e))},
bf2:function bf2(d){this.a=d},
aom:function aom(){},
bj3:function bj3(d,e,f){this.a=d
this.b=e
this.c=f},
ZR:function ZR(){},
cqC:function cqC(d){this.a=d},
aFK:function aFK(){},
aFL:function aFL(){},
apZ:function apZ(){},
a00:function a00(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
a4e:function a4e(d,e){this.c=d
this.a=e},
a4f:function a4f(){this.c=this.a=this.d=null},
aIu:function aIu(d,e,f){var _=this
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
c9k:function c9k(d,e,f){this.a=d
this.b=e
this.c=f},
QW:function QW(){},
a74:function a74(){},
aIw:function aIw(d,e,f){this.c=d
this.d=e
this.a=f},
aFM:function aFM(d,e,f,g){var _=this
_.AU$=d
_.y1=$
_.y2=!0
_.bp=0
_.bQ=!1
_.H=e
_.N$=f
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
aMs:function aMs(){},
apY(d,e){return new E.a0_(new E.tT(d,e,!0,!0,!0,0,E.RQ(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.Yb.prototype={
bcC(){var x,w,v=this
v.at=!1
$.Np.F(0,A.cIC())
x=v.d
w=v.b
x.push(w.c1("notification:new").rO(v.gbDL(),new A.bdJ()))
x.push(w.gRJ().b_(new A.bdK(v)))
$.av.bV$.push(v)
v.j_(!0)},
rt(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.fh)x.j_(!0)},
bDM(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.daK(d)
w=B.a([x],y.e)
t=r.e
J.ik(w,new B.as(t,new A.bdU(x),B.aj(t).i("as<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cw_(w,0,200)
r.f=new B.as(w,new A.bdV(),B.eU(w).i("as<1>")).gT(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.J(s)
u=B.bx(s)
B.dU().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
j_(d){return this.bK1(d)},
afF(){return this.j_(!1)},
bK1(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$j_=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||s.at){x=1
break}o=s.c
n=!1
if(o!=null)if(o.length!==0){n=s.a.e
n=(n==null?"":n).length===0||n!==o}if(n){x=1
break}if(!d){s.x=s.e.length===0
s.ax=null
s.a_()}u=4
x=7
return B.c(s.a.bGU(30),$async$j_)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.as(n,new A.bdY(),B.aj(n).i("as<1>")).gT(0)
s.x=!1
s.ax=null
s.a_()
u=2
x=6
break
case 4:u=3
k=t.pop()
n=B.J(k)
if(n instanceof B.aG){q=n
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
return B.j($async$j_,w)},
a0i(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a0i=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.P1(s.r,30),$async$a0i)
case 7:r=e
if(s.as){x=1
break}p=B.Z(s.e,y.I)
q=p
J.ik(q,r.a)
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
return B.j($async$a0i,w)},
G6(d){return this.bGl(d)},
bGl(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$G6=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.S)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kY(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.as(q,new A.bdX(),y._).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.bGi(B.a([n],y.s)),$async$G6)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.J(i)
B.dU().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$G6,w)},
a0m(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a0m=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.S)(o),++m){l=o[m]
p.push(new B.kY(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.c(r.a.bGh(!0),$async$a0m)
case 7:$.nL().abB()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.as(p,new A.bdW(),B.eU(p).i("as<1>")).gT(0)}throw j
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
return B.j($async$a0m,w)},
Zp(d){return this.bAF(d)},
bAF(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zp=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.bdM(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.bdN(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.eB("DELETE","/api/v1/notifications/"+d.a),$async$Zp)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bdO(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zp,w)},
Zr(d){return this.bAG(d)},
bAG(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zr=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.bdR(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.bdS(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
p=B.Z(d,B.v(d).c)
x=7
return B.c(s.a.bAD(p),$async$Zr)
case 7:if(s.f===0)$.nL().abB()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bdT(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zr,w)},
Zq(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$Zq=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.aj(p).i("as<1>")
o=B.Z(new B.as(p,new A.bdP(),o),o.i("T.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bAE(!0),$async$Zq)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bdQ(),B.eU(o).i("as<1>")).gT(0)}throw m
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
return B.j($async$Zq,w)},
Zn(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$Zn=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.Ch
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bAC(!0),$async$Zn)
case 7:$.nL().abB()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bdL(),B.eU(o).i("as<1>")).gT(0)}throw n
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
return B.j($async$Zn,w)},
a7X(){var x,w,v
this.at=!0
$.Np.J(0,A.cIC())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.S)(x),++v)x[v].U()
D.d.a0(x)
$.av.kG(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a7X()
if($.Yc===x)$.Yc=null
x.eT()}}
A.aCz.prototype={}
A.wa.prototype={
Z(){return new A.aEk(null,null)}}
A.aEk.prototype={
geI(){var x,w=this,v=w.d
if(v===$){x=B.bv(null,C.aS4,null,1,null,w)
w.d!==$&&B.at()
w.d=x
v=x}return v},
ab(){this.ag()
this.a.toString
this.geI().kH(!0)},
bK(){this.cV()
this.ua()},
aR(d){this.b4(d)
this.a.toString},
ua(){var x,w,v=this,u=v.c
u.toString
x=B.jL(u)
v.a.toString
if(x){u=v.geI()
w=u.r
if(w!=null&&w.a!=null)u.aJ()}else{u=v.geI()
w=u.r
if(!(w!=null&&w.a!=null))u.kH(!0)}},
l(){this.geI().l()
this.aS1()},
v(d){var x=null,w=this.a.c,v=w*2.4,u=B.jL(d),t=u?x:this.geI()
return new B.cf(B.aE(B.ca(x,x,!1,x,new A.aBe(t,w,this.a.d,t),D.a4,!1),v,v),x)}}
A.aBe.prototype={
az(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.e()
x=s}if(x==null)x=1
w=new B.d(e.a*0.5,e.b*0.5)
v=e.geA()*0.5
$.I()
s=B.q()
u=this.d
s.sO(new B.d0(D.z,0.5,D.l,t,0,B.a([u.j(0.24+0.3*x),u.j(0)],y.O),t,t).aK(B.cz(w,v)))
d.a5(w,v,s)
s=B.q()
s.r=u.gk()
d.a5(w,this.c*0.5*(0.92+0.08*x),s)},
bY(d){return d.c!==this.c||!d.d.p(0,this.d)||d.b!=this.b}}
A.aaH.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc4())
x.a1$=null
x.a4()},
b7(){this.bi()
this.bh()
this.c5()}}
A.a7T.prototype={
R(){return"_SliverAppVariant."+this.b}}
A.c9j.prototype={
gOT(){return this.dx},
gxD(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
az9(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gxD()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gxD()-x
v=u}t=o.p3
A:{if(C.aaS===t){u=o.c
break A}if(C.ckE===t||C.ckF===t){u=v?1:0
u=B.JK(o.c,F.zn,D.e2,u)
break A}u=n}s=o.gxD()
r=Math.max(x,o.gxD()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bL(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a6,n):p
p=v?o.w:0
return B.cys(E.fM(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
HS(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.p(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cH(this)+"(topPadding: "+D.c.aV(this.dy,1)+", bottomHeight: "+D.c.aV(this.k4,1)+", ...)"},
ga3P(){return this.ry},
ga3C(){return this.to}}
A.a_X.prototype={
Z(){return new A.aIm(null,null)}}
A.aIm.prototype={
btU(){this.a.toString
var x=this.d=null
this.f=D.p2.o3(!1,!1)?C.bFt:x},
btW(){this.a.toString
this.e=null},
ab(){this.ag()
this.btU()
this.btW()},
aR(d){this.b4(d)
this.a.toString},
v(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aH(a2,D.c5,a0).w.r.b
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
a0=B.aH(a2,d,a0).w
e.a.toString
f=p==null?d:p.d.b
if(f==null)f=0
return B.alX(new A.a00(new A.c9j(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.aaS,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aMD.prototype={
b7(){this.bi()
this.bh()
this.hc()},
l(){var x=this,w=x.ar$
if(w!=null)w.M(x.gh0())
x.ar$=null
x.a4()}}
A.bf2.prototype={}
A.aom.prototype={
gMM(){var x,w=this
if(w.N$==null)return 0
switch(B.cG(y.S.a(B.a6.prototype.gam.call(w)).a).a){case 1:x=w.N$.gI().b
break
case 0:x=w.N$.gI().a
break
default:x=null}return x},
aGw(d,e){},
av(){this.y2=!0
this.a41()},
bFA(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bp!==u||v.bQ!==f){v.Or(new A.bj3(v,u,f),y.S)
v.bp=u
v.bQ=f
v.y2=!1}x=v.H!=null&&y.S.a(B.a6.prototype.gam.call(v)).d===0?0+Math.abs(y.S.a(B.a6.prototype.gam.call(v)).f):0
w=v.N$
if(w!=null)w.e5(y.S.a(B.a6.prototype.gam.call(v)).bwo(Math.max(v.gOT(),e-u)+x),!0)
v.y1=x},
pP(d){return this.aOq(d)},
Of(d,e,f){var x=this.N$
if(x!=null)return this.adN(B.aRS(d),x,e,f)
return!1},
h3(d,e){this.ayz(y.x.a(d),e)},
az(d,e){var x,w,v=this
if(v.N$!=null&&v.dy.w){x=y.S
switch(B.q0(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=v.dy.c
w=v.N$
w.toString
w=new B.d(0,x-v.pP(w)-v.gMM())
x=w
break
case 3:x=v.dy.c
w=v.N$
w.toString
w=new B.d(x-v.pP(w)-v.gMM(),0)
x=w
break
case 1:x=v.N$
x.toString
x=new B.d(v.pP(x),0)
break
case 2:x=v.N$
x.toString
x=new B.d(0,v.pP(x))
break
default:x=null}e=e.a8(0,x)
x=v.N$
x.toString
d.fp(x,e)}},
hp(d){this.kO(d)
d.Ms(D.a6Y)}}
A.ZR.prototype={
dh(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a6.prototype.gam.call(q)),o=q.AU$.e
o.toString
x=y.A
w=x.a(o).c.gxD()
o=p.f
v=p.d
q.bFA(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.aa(w-v,0,u)
s=q.H!=null?Math.abs(o):0
v=Math.min(q.gMM(),u)
r=q.AU$.e
r.toString
r=x.a(r).c.gOT()
x=t>0?-p.z+t:t
q.dy=E.mw(x,!0,null,t,w+s,r,v,o,w,null)},
pP(d){return 0},
ia(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cM(v)
w=B.hV(x,g==null?e.gnW():g)}else w=g
x=y.S
switch(B.q0(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=A.cjN(w,v.gMM(),-1/0,1/0,-1/0)
break
case 3:x=A.cjN(w,1/0,-1/0,v.gMM(),-1/0)
break
case 1:x=A.cjN(w,1/0,0,1/0,-1/0)
break
case 2:x=A.cjN(w,1/0,-1/0,1/0,0)
break
default:x=null}v.I5(d,v,f,x)},
yx(){return this.ia(D.cg,null,D.a3,null)},
tv(d){return this.ia(D.cg,null,D.a3,d)},
vE(d,e,f){return this.ia(d,null,e,f)},
tw(d,e){return this.ia(D.cg,d,D.a3,e)}}
A.aFK.prototype={
ba(d){var x
this.h9(d)
x=this.N$
if(x!=null)x.ba(d)},
b2(){this.fY()
var x=this.N$
if(x!=null)x.b2()}}
A.aFL.prototype={}
A.apZ.prototype={
ga3P(){return null},
ga3C(){return null}}
A.a00.prototype={
v(d){return new A.aIw(this.c,!1,null)}}
A.a4e.prototype={
Z(){return new A.a4f()}}
A.a4f.prototype={
bK(){var x,w=this
w.cV()
x=w.d
if(x!=null)x.dy.M(w.ga7l())
x=w.c
x.toString
x=B.mu(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.ac(w.ga7l())},
l(){var x=this.d
if(x!=null)x.dy.M(this.ga7l())
this.a4()},
b9K(){var x,w=this.c.AV(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.ak=v.k4
if(!x){v=w.fd
if(v!=null)v.aJ()}}else if(w!=null)w.bO_(v.k4)},
v(d){return this.a.c}}
A.aIu.prototype={
gaE(){return y.j.a(B.cv.prototype.gaE.call(this))},
iv(d,e){this.vK(d,e)
y.j.a(B.cv.prototype.gaE.call(this)).AU$=this},
qs(){y.j.a(B.cv.prototype.gaE.call(this)).AU$=null
this.a42()},
fl(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.tC(d)
x=d.c
w=t.c
if(x!==w)t=B.O(x)!==B.O(w)||x.HS(w)
else t=!1
if(t){v=y.j.a(B.cv.prototype.gaE.call(u))
u.avd(x,v.bp,v.bQ)
v.av()}},
n_(){this.S6()
y.j.a(B.cv.prototype.gaE.call(this)).av()},
avd(d,e,f){var x=this,w=d.az9(x,e,f),v=x.p2
x.p2=x.hQ(v,x.p1?new A.a4e(w,null):w,null)},
bqp(d,e){this.f.ER(this,new A.c9k(this,d,e))},
m5(d){this.p2=null
this.nd(d)},
nP(d,e){y.j.a(B.cv.prototype.gaE.call(this)).scl(d)},
nV(d,e,f){},
oZ(d,e){y.j.a(B.cv.prototype.gaE.call(this)).scl(null)},
dP(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.QW.prototype={
e9(){return new A.aIu(this.d,this,D.bR)}}
A.a74.prototype={
gOT(){var x=this.AU$.e
x.toString
return y.A.a(x).c.gOT()},
gxD(){var x=this.AU$.e
x.toString
return y.A.a(x).c.gxD()},
aGw(d,e){this.AU$.bqp(d,e)}}
A.aIw.prototype={
bI(d){var x=this.c,w=x.ga3P()
x.ga3C()
w=new A.aFM(null,w,null,B.bg(y.v))
w.bA()
w.scl(null)
return w},
bW(d,e){var x=this.c
e.H=x.ga3P()
x.ga3C()}}
A.aFM.prototype={}
A.aMs.prototype={}
var z=a.updateTypes(["~()","~(aN<p,@>)","~(oA)","~({curve:iG,descendant:a6?,duration:aU,rect:E?})"])
A.clH.prototype={
$0(){return this.a},
$S:43}
A.clI.prototype={
$0(){return this.a.a},
$S:64}
A.clJ.prototype={
$0(){return this.a},
$S:43}
A.chE.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.bdJ.prototype={
$1(d){return B.dU().$1("notification socket: "+B.m(d))},
$S:120}
A.bdK.prototype={
$1(d){var x,w=!1
if(d===D.cC){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.j_(!0)},
$S:275}
A.bdU.prototype={
$1(d){return d.a!==this.a.a},
$S:45}
A.bdV.prototype={
$1(d){return!d.f},
$S:45}
A.bdY.prototype={
$1(d){return!d.f},
$S:45}
A.bdX.prototype={
$1(d){return!d.f},
$S:45}
A.bdW.prototype={
$1(d){return!d.f},
$S:45}
A.bdM.prototype={
$1(d){return d.a!==this.a.a},
$S:45}
A.bdN.prototype={
$1(d){return!d.f},
$S:45}
A.bdO.prototype={
$1(d){return!d.f},
$S:45}
A.bdR.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:45}
A.bdS.prototype={
$1(d){return!d.f},
$S:45}
A.bdT.prototype={
$1(d){return!d.f},
$S:45}
A.bdP.prototype={
$1(d){return!d.f},
$S:45}
A.bdQ.prototype={
$1(d){return!d.f},
$S:45}
A.bdL.prototype={
$1(d){return!d.f},
$S:45}
A.bj3.prototype={
$1(d){this.a.aGw(this.b,this.c)},
$S:z+2}
A.cqC.prototype={
$0(){var x=this.a,w=x.V,v=x.cw
v===$&&B.e()
v=v.b.aa(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cw
x.V=w.b.aa(w.a.gk())
x.y2=!0
x.a41()},
$S:0}
A.c9k.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.avd(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.aaH.prototype
x.aS1=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cIC","cXD",0)
var t
w(t=A.Yb.prototype,"gbDL","bDM",1)
v(t,"gea","l",0)
u(A.ZR.prototype,"gvD",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["ia","yx","tv","vE","tw"],3,0,0)
v(A.a4f.prototype,"ga7l","b9K",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.jp,[A.clH,A.clI,A.clJ,A.cqC,A.c9k])
u(A.chE,B.ko)
u(A.aCz,B.im)
u(A.Yb,A.aCz)
v(B.hh,[A.bdJ,A.bdK,A.bdU,A.bdV,A.bdY,A.bdX,A.bdW,A.bdM,A.bdN,A.bdO,A.bdR,A.bdS,A.bdT,A.bdP,A.bdQ,A.bdL,A.bj3])
v(B.a0,[A.wa,A.a_X,A.a4e])
v(B.a_,[A.aaH,A.aMD,A.a4f])
u(A.aEk,A.aaH)
u(A.aBe,B.mW)
u(A.a7T,B.kb)
v(B.a7,[A.apZ,A.bf2,A.a74])
u(A.c9j,A.apZ)
u(A.aIm,A.aMD)
u(A.aFK,E.el)
u(A.aFL,A.aFK)
u(A.aom,A.aFL)
u(A.ZR,A.aom)
u(A.a00,B.K)
u(A.aIu,B.cv)
u(A.QW,B.bh)
u(A.aIw,A.QW)
u(A.aMs,A.ZR)
u(A.aFM,A.aMs)
x(A.aCz,B.eR)
w(A.aaH,B.c7)
w(A.aMD,B.fA)
w(A.aFK,B.bS)
x(A.aFL,E.ZQ)
x(A.aMs,A.a74)})()
B.jg(b.typeUniverse,JSON.parse('{"Yb":{"ar":[],"eR":[]},"wa":{"a0":[],"l":[]},"aEk":{"a_":["wa"]},"aBe":{"ar":[]},"a_X":{"a0":[],"l":[]},"aIm":{"a_":["a_X"]},"cZt":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"aom":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"ZR":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"a4e":{"a0":[],"l":[]},"a00":{"K":[],"l":[]},"a4f":{"a_":["a4e"]},"aIu":{"cv":[],"cb":[],"A":[]},"QW":{"bh":[],"l":[]},"aIw":{"QW":[],"bh":[],"l":[]},"aFM":{"a74":[],"el":[],"bS":["a8"],"a6":[],"bo":[]}}'))
var y=(function rtii(){var x=B.N
return{I:x("kY"),v:x("hA"),e:x("w<kY>"),O:x("w<b>"),d:x("w<jB<@>>"),s:x("w<p>"),t:x("aY<p,@>"),P:x("aN<p,@>"),f:x("aN<@,@>"),w:x("hH"),x:x("a8"),y:x("cZt"),S:x("oA"),N:x("p"),_:x("as<kY>"),j:x("a74"),A:x("QW"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a77=new G.cQ(54,54,27,null)
C.aS4=new B.aU(115e4)
C.MU=new B.D(14,10,14,0)
C.N9=new B.D(16,6,16,0)
C.aVc=new B.D(16,8,16,6)
C.aW6=new B.D(9,4.5,9,4.5)
C.aWl=new B.D(5,0,5,0)
C.b_F=new B.ad(61974,"MaterialIcons",!1)
C.oR=new B.ad(61495,"MaterialIcons",!1)
C.OI=new B.ad(63024,"MaterialIcons",!1)
C.b0f=new B.ad(63268,"MaterialIcons",!1)
C.u4=new B.ad(983079,"MaterialIcons",!1)
C.P0=new B.ad(983082,"MaterialIcons",!1)
C.OO=new B.ad(63239,"MaterialIcons",!1)
C.bmM=x(["actor","fromUser","user","sender"],y.s)
C.Ch=x([],y.e)
C.brc=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bB4={room:0,post:1}
C.bxB=new B.aX(C.bB4,["roomId","postId"],B.N("aX<p,p>"))
C.aTz=new B.D(11,11,11,11)
C.bFt=new A.bf2(1/0)
C.a7K=new B.bG(3.5,null,null,null)
C.q1=new B.bG(4.5,null,null,null)
C.aaS=new A.a7T(0,"small")
C.ckE=new A.a7T(1,"medium")
C.ckF=new A.a7T(2,"large")})();(function staticFields(){$.Yc=null})()};
(a=>{a["rhMSuVAiYxzdAJkpBYyXJqqP7C8="]=a.current})($__dart_deferred_initializers__);