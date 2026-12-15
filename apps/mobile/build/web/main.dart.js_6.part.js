((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
d9S(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aMT(d.h(0,"notification")),h=i.gd4(i)?i:d,g=B.fY(A.aMT(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.bmT[x]
v=A.iR(h.h(0,w))
if(v!=null&&!g.aN(w))g.q(0,w,v)}for(u=C.bta.ghK(),u=u.gap(u);u.B();){t=u.gX()
s=A.iR(A.aMT(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d0(t.b,new A.cl0(s))}r=j.a=A.d54(h,C.biB)
if(r.gak(r))j.a=A.aMT(g.h(0,"actor"))
u=j.a
if(u.gd4(u)){g.d0("actor",new A.cl1(j))
q=A.iR(j.a.h(0,"id"))
if(q==null)q=A.iR(j.a.h(0,"userId"))
if(q!=null)g.d0("actorId",new A.cl2(q))}u=A.iR(h.h(0,"type"))
if(u==null)u=A.iR(h.h(0,"event"))
if(u==null)u=A.iR(h.h(0,"kind"))
if(u==null)u=A.iR(h.h(0,"notificationType"))
if(u==null)u=A.iR(g.h(0,"type"))
p=A.da1(u==null?A.iR(g.h(0,"event")):u)
u=A.iR(j.a.h(0,k))
if(u==null)u=A.iR(j.a.h(0,"name"))
o=u==null?A.iR(j.a.h(0,"username")):u
if(o==null)o=A.iR(g.h(0,k))
u=A.iR(h.h(0,"title"))
n=u==null?A.iR(h.h(0,"heading")):u
if(n==null)n=A.d82(p,o)
u=A.iR(h.h(0,"body"))
if(u==null)u=A.iR(h.h(0,"message"))
if(u==null)u=A.iR(h.h(0,"text"))
m=u==null?A.iR(h.h(0,"content")):u
if(m==null)m=A.d81(p,o)
u=A.crE(h.h(0,"createdAt"))
if(u==null)u=A.crE(h.h(0,"created_at"))
l=u==null?A.crE(h.h(0,"timestamp")):u
if(l==null)l=new B.b6(Date.now(),0,!1)
u=A.iR(h.h(0,"id"))
if(u==null)u=A.iR(h.h(0,"notificationId"))
s=u==null?A.iR(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kS(u)
if(!(t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1"))){u=h.h(0,"isRead")
t=J.kS(u)
u=t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1")}else u=!0
return new B.kW(s,p,n,m,g,u,l)},
da1(d){var x,w="like",v="comment",u="room_live",t=D.e.O(d==null?"":d)
t=B.ke(t.toLowerCase(),":","_")
t=B.ke(t,"-","_")
x=B.ke(t," ","_")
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
d82(d,e){var x=D.e.O(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
d81(d,e){var x=D.e.O(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aMT(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cZ(0,new A.cgY(),y.N,y.z)
return B.C(y.N,y.z)},
d54(d,e){var x,w
for(x=0;x<4;++x){w=A.aMT(d.h(0,e[x]))
if(w.gd4(w))return w}return B.C(y.N,y.z)},
iR(d){var x
if(typeof d=="string"){x=D.e.O(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
crE(d){var x,w,v
if(d==null)return null
if(d instanceof B.b6)return d
if(typeof d=="number")return new B.b6(B.hO(D.c.ag(d),0,!0),0,!0).jE()
x=B.m(d)
w=B.dC(x,null)
if(w!=null&&x.length>=10)return new B.b6(B.hO(w,0,!0),0,!0).jE()
v=B.mX(x)
return v==null?null:v.jE()},
cl0:function cl0(d){this.a=d},
cl1:function cl1(d){this.a=d},
cl2:function cl2(d){this.a=d},
cgY:function cgY(){},
czw(d,e){var x,w=$.XZ,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a7T()
v=B.a([],y.d)
x=new A.XY(d,e,d.e,v,C.C2,$.ao())
x.bct()
return $.XZ=x},
cWO(){var x=$.XZ
$.XZ=null
if(x==null||x.as)return
x.a7T()
x.e=C.C2
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
XY:function XY(d,e,f,g,h,i){var _=this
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
bdn:function bdn(){},
bdo:function bdo(d){this.a=d},
bdy:function bdy(d){this.a=d},
bdz:function bdz(){},
bdC:function bdC(){},
bdB:function bdB(){},
bdA:function bdA(){},
bdq:function bdq(d){this.a=d},
bdr:function bdr(){},
bds:function bds(){},
bdv:function bdv(d){this.a=d},
bdw:function bdw(){},
bdx:function bdx(){},
bdt:function bdt(){},
bdu:function bdu(){},
bdp:function bdp(){},
aCo:function aCo(){},
w6:function w6(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aE9:function aE9(d,e){var _=this
_.d=$
_.bM$=d
_.a1$=e
_.c=_.a=null},
aB3:function aB3(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
aaw:function aaw(){},
bo2(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a_J(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a7I:function a7I(d,e){this.a=d
this.b=e},
c8D:function c8D(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
a_J:function a_J(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
aIa:function aIa(d,e){var _=this
_.f=_.e=_.d=null
_.aQ$=d
_.aq$=e
_.c=_.a=null},
aMr:function aMr(){},
cj6(d,e,f,g,h){return d==null?null:d.i1(new B.H(f,h,g,e))},
beG:function beG(d){this.a=d},
aoc:function aoc(){},
biE:function biE(d,e,f){this.a=d
this.b=e
this.c=f},
ZD:function ZD(){},
cpV:function cpV(d){this.a=d},
aFy:function aFy(){},
aFz:function aFz(){},
apP:function apP(){},
a_N:function a_N(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
a43:function a43(d,e){this.c=d
this.a=e},
a44:function a44(){this.c=this.a=this.d=null},
aIi:function aIi(d,e,f){var _=this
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
c8E:function c8E(d,e,f){this.a=d
this.b=e
this.c=f},
QK:function QK(){},
a6U:function a6U(){},
aIk:function aIk(d,e,f){this.c=d
this.d=e
this.a=f},
aFA:function aFA(d,e,f,g){var _=this
_.AS$=d
_.y1=$
_.y2=!0
_.bo=0
_.bO=!1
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
aMg:function aMg(){},
apO(d,e){return new E.a_M(new E.tO(d,e,!0,!0,!0,0,E.RD(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.XY.prototype={
bct(){var x,w,v=this
v.at=!1
$.Nf.F(0,A.cHT())
x=v.d
w=v.b
x.push(w.c_("notification:new").rJ(v.gbDB(),new A.bdn()))
x.push(w.gRF().aY(new A.bdo(v)))
$.au.bS$.push(v)
v.iY(!0)},
ro(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.fd)x.iY(!0)},
bDC(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.d9S(d)
w=B.a([x],y.e)
t=r.e
J.ii(w,new B.ar(t,new A.bdy(x),B.ai(t).i("ar<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cvf(w,0,200)
r.f=new B.ar(w,new A.bdz(),B.eT(w).i("ar<1>")).gR(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.I(s)
u=B.bv(s)
B.dT().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
iY(d){return this.bJS(d)},
afA(){return this.iY(!1)},
bJS(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$iY=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||s.at){x=1
break}o=s.c
n=!1
if(o!=null)if(o.length!==0){n=s.a.e
n=(n==null?"":n).length===0||n!==o}if(n){x=1
break}if(!d){s.x=s.e.length===0
s.ax=null
s.a_()}u=4
x=7
return B.c(s.a.bGK(30),$async$iY)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.ar(n,new A.bdC(),B.ai(n).i("ar<1>")).gR(0)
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
return B.j($async$iY,w)},
a0f(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a0f=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.P_(s.r,30),$async$a0f)
case 7:r=e
if(s.as){x=1
break}p=B.Y(s.e,y.I)
q=p
J.ii(q,r.a)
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
return B.j($async$a0f,w)},
G4(d){return this.bGb(d)},
bGb(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$G4=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.Q)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kW(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.ar(q,new A.bdB(),y._).gR(0)
s.a_()
u=4
x=7
return B.c(s.a.bG8(B.a([n],y.s)),$async$G4)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.I(i)
B.dT().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$G4,w)},
a0j(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a0j=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.Q)(o),++m){l=o[m]
p.push(new B.kW(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.c(r.a.bG7(!0),$async$a0j)
case 7:$.nH().abw()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.ar(p,new A.bdA(),B.eT(p).i("ar<1>")).gR(0)}throw j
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
return B.j($async$a0j,w)},
Zl(d){return this.bAv(d)},
bAv(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zl=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.ai(q).i("ar<1>")
p=B.Y(new B.ar(q,new A.bdq(d),p),p.i("S.E"))
s.e=p
s.f=new B.ar(p,new A.bdr(),B.ai(p).i("ar<1>")).gR(0)
s.a_()
u=4
x=7
return B.c(s.a.ez("DELETE","/api/v1/notifications/"+d.a),$async$Zl)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.bds(),B.eT(p).i("ar<1>")).gR(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zl,w)},
Zn(d){return this.bAw(d)},
bAw(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zn=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.ai(q).i("ar<1>")
p=B.Y(new B.ar(q,new A.bdv(d),p),p.i("S.E"))
s.e=p
s.f=new B.ar(p,new A.bdw(),B.ai(p).i("ar<1>")).gR(0)
s.a_()
u=4
p=B.Y(d,B.v(d).c)
x=7
return B.c(s.a.bAt(p),$async$Zn)
case 7:if(s.f===0)$.nH().abw()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.bdx(),B.eT(p).i("ar<1>")).gR(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zn,w)},
Zm(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$Zm=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.ai(p).i("ar<1>")
o=B.Y(new B.ar(p,new A.bdt(),o),o.i("S.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bAu(!0),$async$Zm)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.bdu(),B.eT(o).i("ar<1>")).gR(0)}throw m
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
return B.j($async$Zm,w)},
Zj(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$Zj=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.C2
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bAs(!0),$async$Zj)
case 7:$.nH().abw()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.bdp(),B.eT(o).i("ar<1>")).gR(0)}throw n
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
return B.j($async$Zj,w)},
a7T(){var x,w,v
this.at=!0
$.Nf.J(0,A.cHT())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.Q)(x),++v)x[v].T()
D.d.a0(x)
$.au.kD(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a7T()
if($.XZ===x)$.XZ=null
x.eS()}}
A.aCo.prototype={}
A.w6.prototype={
Z(){return new A.aE9(null,null)}}
A.aE9.prototype={
geG(){var x,w=this,v=w.d
if(v===$){x=B.bu(null,C.aOw,null,1,null,w)
w.d!==$&&B.as()
w.d=x
v=x}return v},
a8(){this.af()
this.a.toString
this.geG().kE(!0)},
bI(){this.cT()
this.u5()},
aP(d){this.b4(d)
this.a.toString},
u5(){var x,w,v=this,u=v.c
u.toString
x=B.jJ(u)
v.a.toString
if(x){u=v.geG()
w=u.r
if(w!=null&&w.a!=null)u.aJ()}else{u=v.geG()
w=u.r
if(!(w!=null&&w.a!=null))u.kE(!0)}},
l(){this.geG().l()
this.aRV()},
u(d){var x=null,w=this.a.c,v=w*2.4,u=B.jJ(d),t=u?x:this.geG()
return new B.ce(B.aC(B.c8(x,x,!1,x,new A.aB3(t,w,this.a.d,t),D.a4,!1),v,v),x)}}
A.aB3.prototype={
az(d,e){var x,w,v,u,t=null,s=this.b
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
A.aaw.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc1())
x.a1$=null
x.a4()},
b7(){this.bi()
this.bh()
this.c2()}}
A.a7I.prototype={
P(){return"_SliverAppVariant."+this.b}}
A.c8D.prototype={
gOR(){return this.dx},
gxB(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
az2(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gxB()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gxB()-x
v=u}t=o.p3
A:{if(C.aae===t){u=o.c
break A}if(C.cfm===t||C.cfn===t){u=v?1:0
u=B.JC(o.c,F.z8,D.e0,u)
break A}u=n}s=o.gxB()
r=Math.max(x,o.gxB()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bK(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a6,n):p
p=v?o.w:0
return B.cxI(E.fG(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
HQ(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.p(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cF(this)+"(topPadding: "+D.c.aS(this.dy,1)+", bottomHeight: "+D.c.aS(this.k4,1)+", ...)"},
ga3M(){return this.ry},
ga3z(){return this.to}}
A.a_J.prototype={
Z(){return new A.aIa(null,null)}}
A.aIa.prototype={
btK(){this.a.toString
var x=this.d=null
this.f=D.oW.nY(!1,!1)?C.bAN:x},
btM(){this.a.toString
this.e=null},
a8(){this.af()
this.btK()
this.btM()},
aP(d){this.b4(d)
this.a.toString},
u(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aF(a2,D.c4,a0).w.r.b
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
return B.alM(new A.a_N(new A.c8D(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.aae,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aMr.prototype={
b7(){this.bi()
this.bh()
this.hm()},
l(){var x=this,w=x.aq$
if(w!=null)w.M(x.gh7())
x.aq$=null
x.a4()}}
A.beG.prototype={}
A.aoc.prototype={
gMK(){var x,w=this
if(w.L$==null)return 0
switch(B.cE(y.S.a(B.a6.prototype.gam.call(w)).a).a){case 1:x=w.L$.gI().b
break
case 0:x=w.L$.gI().a
break
default:x=null}return x},
aGq(d,e){},
ar(){this.y2=!0
this.a3Z()},
bFq(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bo!==u||v.bO!==f){v.Op(new A.biE(v,u,f),y.S)
v.bo=u
v.bO=f
v.y2=!1}x=v.G!=null&&y.S.a(B.a6.prototype.gam.call(v)).d===0?0+Math.abs(y.S.a(B.a6.prototype.gam.call(v)).f):0
w=v.L$
if(w!=null)w.e5(y.S.a(B.a6.prototype.gam.call(v)).bwe(Math.max(v.gOR(),e-u)+x),!0)
v.y1=x},
pJ(d){return this.aOj(d)},
Od(d,e,f){var x=this.L$
if(x!=null)return this.adI(B.aRC(d),x,e,f)
return!1},
h_(d,e){this.ays(y.x.a(d),e)},
az(d,e){var x,w,v=this
if(v.L$!=null&&v.dy.w){x=y.S
switch(B.pV(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=v.dy.c
w=v.L$
w.toString
w=new B.d(0,x-v.pJ(w)-v.gMK())
x=w
break
case 3:x=v.dy.c
w=v.L$
w.toString
w=new B.d(x-v.pJ(w)-v.gMK(),0)
x=w
break
case 1:x=v.L$
x.toString
x=new B.d(v.pJ(x),0)
break
case 2:x=v.L$
x.toString
x=new B.d(0,v.pJ(x))
break
default:x=null}e=e.a9(0,x)
x=v.L$
x.toString
d.fm(x,e)}},
hn(d){this.kL(d)
d.Mq(D.a6j)}}
A.ZD.prototype={
dg(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a6.prototype.gam.call(q)),o=q.AS$.e
o.toString
x=y.A
w=x.a(o).c.gxB()
o=p.f
v=p.d
q.bFq(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.aa(w-v,0,u)
s=q.G!=null?Math.abs(o):0
v=Math.min(q.gMK(),u)
r=q.AS$.e
r.toString
r=x.a(r).c.gOR()
x=t>0?-p.z+t:t
q.dy=E.mv(x,!0,null,t,w+s,r,v,o,w,null)},
pJ(d){return 0},
i7(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cJ(v)
w=B.hS(x,g==null?e.gnS():g)}else w=g
x=y.S
switch(B.pV(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=A.cj6(w,v.gMK(),-1/0,1/0,-1/0)
break
case 3:x=A.cj6(w,1/0,-1/0,v.gMK(),-1/0)
break
case 1:x=A.cj6(w,1/0,0,1/0,-1/0)
break
case 2:x=A.cj6(w,1/0,-1/0,1/0,0)
break
default:x=null}v.I3(d,v,f,x)},
yv(){return this.i7(D.cf,null,D.a3,null)},
tq(d){return this.i7(D.cf,null,D.a3,d)},
vC(d,e,f){return this.i7(d,null,e,f)},
tr(d,e){return this.i7(D.cf,d,D.a3,e)}}
A.aFy.prototype={
ba(d){var x
this.h4(d)
x=this.L$
if(x!=null)x.ba(d)},
b2(){this.fV()
var x=this.L$
if(x!=null)x.b2()}}
A.aFz.prototype={}
A.apP.prototype={
ga3M(){return null},
ga3z(){return null}}
A.a_N.prototype={
u(d){return new A.aIk(this.c,!1,null)}}
A.a43.prototype={
Z(){return new A.a44()}}
A.a44.prototype={
bI(){var x,w=this
w.cT()
x=w.d
if(x!=null)x.dy.M(w.ga7i())
x=w.c
x.toString
x=B.mt(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.aa(w.ga7i())},
l(){var x=this.d
if(x!=null)x.dy.M(this.ga7i())
this.a4()},
b9B(){var x,w=this.c.AT(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.ai=v.k4
if(!x){v=w.fc
if(v!=null)v.aJ()}}else if(w!=null)w.bNQ(v.k4)},
u(d){return this.a.c}}
A.aIi.prototype={
gaI(){return y.j.a(B.cs.prototype.gaI.call(this))},
is(d,e){this.vI(d,e)
y.j.a(B.cs.prototype.gaI.call(this)).AS$=this},
qn(){y.j.a(B.cs.prototype.gaI.call(this)).AS$=null
this.a4_()},
fi(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.tx(d)
x=d.c
w=t.c
if(x!==w)t=B.N(x)!==B.N(w)||x.HQ(w)
else t=!1
if(t){v=y.j.a(B.cs.prototype.gaI.call(u))
u.av7(x,v.bo,v.bO)
v.ar()}},
mW(){this.S3()
y.j.a(B.cs.prototype.gaI.call(this)).ar()},
av7(d,e,f){var x=this,w=d.az2(x,e,f),v=x.p2
x.p2=x.hP(v,x.p1?new A.a43(w,null):w,null)},
bqg(d,e){this.f.EP(this,new A.c8E(this,d,e))},
m0(d){this.p2=null
this.n9(d)},
nL(d,e){y.j.a(B.cs.prototype.gaI.call(this)).sck(d)},
nR(d,e,f){},
oT(d,e){y.j.a(B.cs.prototype.gaI.call(this)).sck(null)},
dP(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.QK.prototype={
e9(){return new A.aIi(this.d,this,D.bR)}}
A.a6U.prototype={
gOR(){var x=this.AS$.e
x.toString
return y.A.a(x).c.gOR()},
gxB(){var x=this.AS$.e
x.toString
return y.A.a(x).c.gxB()},
aGq(d,e){this.AS$.bqg(d,e)}}
A.aIk.prototype={
bG(d){var x=this.c,w=x.ga3M()
x.ga3z()
w=new A.aFA(null,w,null,B.be(y.v))
w.bz()
w.sck(null)
return w},
bT(d,e){var x=this.c
e.G=x.ga3M()
x.ga3z()}}
A.aFA.prototype={}
A.aMg.prototype={}
var z=a.updateTypes(["~()","~(aL<p,@>)","~(ov)","~({curve:iE,descendant:a6?,duration:aT,rect:H?})"])
A.cl0.prototype={
$0(){return this.a},
$S:42}
A.cl1.prototype={
$0(){return this.a.a},
$S:63}
A.cl2.prototype={
$0(){return this.a},
$S:42}
A.cgY.prototype={
$2(d,e){return new B.aX(B.m(d),e,y.t)},
$S:6}
A.bdn.prototype={
$1(d){return B.dT().$1("notification socket: "+B.m(d))},
$S:109}
A.bdo.prototype={
$1(d){var x,w=!1
if(d===D.cz){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.iY(!0)},
$S:359}
A.bdy.prototype={
$1(d){return d.a!==this.a.a},
$S:46}
A.bdz.prototype={
$1(d){return!d.f},
$S:46}
A.bdC.prototype={
$1(d){return!d.f},
$S:46}
A.bdB.prototype={
$1(d){return!d.f},
$S:46}
A.bdA.prototype={
$1(d){return!d.f},
$S:46}
A.bdq.prototype={
$1(d){return d.a!==this.a.a},
$S:46}
A.bdr.prototype={
$1(d){return!d.f},
$S:46}
A.bds.prototype={
$1(d){return!d.f},
$S:46}
A.bdv.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:46}
A.bdw.prototype={
$1(d){return!d.f},
$S:46}
A.bdx.prototype={
$1(d){return!d.f},
$S:46}
A.bdt.prototype={
$1(d){return!d.f},
$S:46}
A.bdu.prototype={
$1(d){return!d.f},
$S:46}
A.bdp.prototype={
$1(d){return!d.f},
$S:46}
A.biE.prototype={
$1(d){this.a.aGq(this.b,this.c)},
$S:z+2}
A.cpV.prototype={
$0(){var x=this.a,w=x.V,v=x.cC
v===$&&B.e()
v=v.b.ad(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cC
x.V=w.b.ad(w.a.gk())
x.y2=!0
x.a3Z()},
$S:0}
A.c8E.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.av7(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.aaw.prototype
x.aRV=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cHT","cWO",0)
var t
w(t=A.XY.prototype,"gbDB","bDC",1)
v(t,"gea","l",0)
u(A.ZD.prototype,"gvB",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["i7","yv","tq","vC","tr"],3,0,0)
v(A.a44.prototype,"ga7i","b9B",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.jo,[A.cl0,A.cl1,A.cl2,A.cpV,A.c8E])
u(A.cgY,B.km)
u(A.aCo,B.ik)
u(A.XY,A.aCo)
v(B.hf,[A.bdn,A.bdo,A.bdy,A.bdz,A.bdC,A.bdB,A.bdA,A.bdq,A.bdr,A.bds,A.bdv,A.bdw,A.bdx,A.bdt,A.bdu,A.bdp,A.biE])
v(B.a0,[A.w6,A.a_J,A.a43])
v(B.a_,[A.aaw,A.aMr,A.a44])
u(A.aE9,A.aaw)
u(A.aB3,B.mV)
u(A.a7I,B.k7)
v(B.a7,[A.apP,A.beG,A.a6U])
u(A.c8D,A.apP)
u(A.aIa,A.aMr)
u(A.aFy,E.ek)
u(A.aFz,A.aFy)
u(A.aoc,A.aFz)
u(A.ZD,A.aoc)
u(A.a_N,B.J)
u(A.aIi,B.cs)
u(A.QK,B.bh)
u(A.aIk,A.QK)
u(A.aMg,A.ZD)
u(A.aFA,A.aMg)
x(A.aCo,B.eQ)
w(A.aaw,B.c4)
w(A.aMr,B.fD)
w(A.aFy,B.bQ)
x(A.aFz,E.ZC)
x(A.aMg,A.a6U)})()
B.je(b.typeUniverse,JSON.parse('{"XY":{"ap":[],"eQ":[]},"w6":{"a0":[],"l":[]},"aE9":{"a_":["w6"]},"aB3":{"ap":[]},"a_J":{"a0":[],"l":[]},"aIa":{"a_":["a_J"]},"cYD":{"ek":[],"bQ":["a8"],"a6":[],"bn":[]},"aoc":{"ek":[],"bQ":["a8"],"a6":[],"bn":[]},"ZD":{"ek":[],"bQ":["a8"],"a6":[],"bn":[]},"a43":{"a0":[],"l":[]},"a_N":{"J":[],"l":[]},"a44":{"a_":["a43"]},"aIi":{"cs":[],"c9":[],"A":[]},"QK":{"bh":[],"l":[]},"aIk":{"QK":[],"bh":[],"l":[]},"aFA":{"a6U":[],"ek":[],"bQ":["a8"],"a6":[],"bn":[]}}'))
var y=(function rtii(){var x=B.O
return{I:x("kW"),v:x("hy"),e:x("w<kW>"),O:x("w<b>"),d:x("w<jz<@>>"),s:x("w<p>"),t:x("aX<p,@>"),P:x("aL<p,@>"),f:x("aL<@,@>"),w:x("hF"),x:x("a8"),y:x("cYD"),S:x("ov"),N:x("p"),_:x("ar<kW>"),j:x("a6U"),A:x("QK"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a6t=new G.cQ(54,54,27,null)
C.aOw=new B.aT(115e4)
C.Mr=new B.D(14,10,14,0)
C.MH=new B.D(16,6,16,0)
C.aRD=new B.D(16,8,16,6)
C.aSx=new B.D(9,4.5,9,4.5)
C.aSM=new B.D(5,0,5,0)
C.aWS=new B.ac(61974,"MaterialIcons",!1)
C.oK=new B.ac(61495,"MaterialIcons",!1)
C.Of=new B.ac(63024,"MaterialIcons",!1)
C.aXs=new B.ac(63268,"MaterialIcons",!1)
C.tL=new B.ac(983079,"MaterialIcons",!1)
C.Ox=new B.ac(983082,"MaterialIcons",!1)
C.Ol=new B.ac(63239,"MaterialIcons",!1)
C.biB=x(["actor","fromUser","user","sender"],y.s)
C.C2=x([],y.e)
C.bmT=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bwE={room:0,post:1}
C.bta=new B.aW(C.bwE,["roomId","postId"],B.O("aW<p,p>"))
C.aQ_=new B.D(11,11,11,11)
C.bAN=new A.beG(1/0)
C.a75=new B.bD(3.5,null,null,null)
C.pU=new B.bD(4.5,null,null,null)
C.aae=new A.a7I(0,"small")
C.cfm=new A.a7I(1,"medium")
C.cfn=new A.a7I(2,"large")})();(function staticFields(){$.XZ=null})()};
(a=>{a["7+GTvtk5H/8rX4rHwJ6tmen942E="]=a.current})($__dart_deferred_initializers__);