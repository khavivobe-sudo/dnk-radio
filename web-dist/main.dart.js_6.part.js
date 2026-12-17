((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,G,E,F,A={
ddR(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aO1(d.h(0,"notification")),h=i.gd5(i)?i:d,g=B.h2(A.aO1(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.btp[x]
v=A.iV(h.h(0,w))
if(v!=null&&!g.aO(w))g.p(0,w,v)}for(u=C.bzX.ghN(),u=u.gar(u);u.B();){t=u.gV()
s=A.iV(A.aO1(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d1(t.b,new A.coG(s))}r=j.a=A.d93(h,C.boY)
if(r.gaf(r))j.a=A.aO1(g.h(0,"actor"))
u=j.a
if(u.gd5(u)){g.d1("actor",new A.coH(j))
q=A.iV(j.a.h(0,"id"))
if(q==null)q=A.iV(j.a.h(0,"userId"))
if(q!=null)g.d1("actorId",new A.coI(q))}u=A.iV(h.h(0,"type"))
if(u==null)u=A.iV(h.h(0,"event"))
if(u==null)u=A.iV(h.h(0,"kind"))
if(u==null)u=A.iV(h.h(0,"notificationType"))
if(u==null)u=A.iV(g.h(0,"type"))
p=A.de0(u==null?A.iV(g.h(0,"event")):u)
u=A.iV(j.a.h(0,k))
if(u==null)u=A.iV(j.a.h(0,"name"))
o=u==null?A.iV(j.a.h(0,"username")):u
if(o==null)o=A.iV(g.h(0,k))
u=A.iV(h.h(0,"title"))
n=u==null?A.iV(h.h(0,"heading")):u
if(n==null)n=A.dc0(p,o)
u=A.iV(h.h(0,"body"))
if(u==null)u=A.iV(h.h(0,"message"))
if(u==null)u=A.iV(h.h(0,"text"))
m=u==null?A.iV(h.h(0,"content")):u
if(m==null)m=A.dc_(p,o)
u=A.cvr(h.h(0,"createdAt"))
if(u==null)u=A.cvr(h.h(0,"created_at"))
l=u==null?A.cvr(h.h(0,"timestamp")):u
if(l==null)l=new B.b9(Date.now(),0,!1)
u=A.iV(h.h(0,"id"))
if(u==null)u=A.iV(h.h(0,"notificationId"))
s=u==null?A.iV(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kU(u)
if(!(t.q(u,!0)||t.q(u,1)||t.q(u,"true")||t.q(u,"1"))){u=h.h(0,"isRead")
t=J.kU(u)
u=t.q(u,!0)||t.q(u,1)||t.q(u,"true")||t.q(u,"1")}else u=!0
return new B.kY(s,p,n,m,g,u,l)},
de0(d){var x,w="like",v="comment",u="room_live",t=D.e.O(d==null?"":d)
t=B.kj(t.toLowerCase(),":","_")
t=B.kj(t,"-","_")
x=B.kj(t," ","_")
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
default:if(D.e.bU(x,"follow_"))return"follow"
if(D.e.bU(x,w))return w
if(D.e.bU(x,v))return v
if(D.e.bU(x,"room_")||D.e.A(x,"live"))return u
return x}},
dc0(d,e){var x=D.e.O(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
dc_(d,e){var x=D.e.O(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aO1(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cW(0,new A.ckz(),y.N,y.z)
return B.C(y.N,y.z)},
d93(d,e){var x,w
for(x=0;x<4;++x){w=A.aO1(d.h(0,e[x]))
if(w.gd5(w))return w}return B.C(y.N,y.z)},
iV(d){var x
if(typeof d=="string"){x=D.e.O(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
cvr(d){var x,w,v
if(d==null)return null
if(d instanceof B.b9)return d
if(typeof d=="number")return new B.b9(B.i4(D.c.ah(d),0,!0),0,!0).jE()
x=B.m(d)
w=B.dL(x,null)
if(w!=null&&x.length>=10)return new B.b9(B.i4(w,0,!0),0,!0).jE()
v=B.n4(x)
return v==null?null:v.jE()},
coG:function coG(d){this.a=d},
coH:function coH(d){this.a=d},
coI:function coI(d){this.a=d},
ckz:function ckz(){},
cDk(d,e){var x,w=$.YA,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a8B()
v=B.a([],y.d)
x=new A.Yz(d,e,d.e,v,C.CV,$.ap())
x.bdt()
return $.YA=x},
d_I(){var x=$.YA
$.YA=null
if(x==null||x.as)return
x.a8B()
x.e=C.CV
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
Yz:function Yz(d,e,f,g,h,i){var _=this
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
beT:function beT(){},
beU:function beU(d){this.a=d},
bf3:function bf3(d){this.a=d},
bf4:function bf4(){},
bf7:function bf7(){},
bf6:function bf6(){},
bf5:function bf5(){},
beW:function beW(d){this.a=d},
beX:function beX(){},
beY:function beY(){},
bf0:function bf0(d){this.a=d},
bf1:function bf1(){},
bf2:function bf2(){},
beZ:function beZ(){},
bf_:function bf_(){},
beV:function beV(){},
aDh:function aDh(){},
tN:function tN(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aF5:function aF5(d,e){var _=this
_.d=$
_.bs$=d
_.a1$=e
_.c=_.a=null},
aBV:function aBV(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
abj:function abj(){},
bpJ(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a0i(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a8o:function a8o(d,e){this.a=d
this.b=e},
cc2:function cc2(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
a0i:function a0i(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
aJb:function aJb(d,e){var _=this
_.f=_.e=_.d=null
_.aR$=d
_.b0$=e
_.c=_.a=null},
aNA:function aNA(){},
aqB(d,e){return new E.a0m(new E.r4(d,e,!0,!0,!0,0,E.JU(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
G=c[39]
E=c[11]
F=c[6]
A=a.updateHolder(c[14],A)
C=c[31]
A.Yz.prototype={
bdt(){var x,w,v=this
v.at=!1
$.NR.F(0,A.cLE())
x=v.d
w=v.b
x.push(w.c3("notification:new").rM(v.gbEQ(),new A.beT()))
x.push(w.gS3().aZ(new A.beU(v)))
$.av.bX$.push(v)
v.j_(!0)},
pY(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.f2)x.j_(!0)},
bER(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.ddR(d)
w=B.a([x],y.e)
t=r.e
J.ij(w,new B.ar(t,new A.bf3(x),B.aj(t).j("ar<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cz3(w,0,200)
r.f=new B.ar(w,new A.bf4(),B.f_(w).j("ar<1>")).gT(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.K(s)
u=B.bx(s)
B.dX().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
j_(d){return this.bLa(d)},
agt(){return this.j_(!1)},
bLa(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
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
return B.c(s.a.bHY(30),$async$j_)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.ar(n,new A.bf7(),B.aj(n).j("ar<1>")).gT(0)
s.x=!1
s.ax=null
s.a_()
u=2
x=6
break
case 4:u=3
k=t.pop()
n=B.K(k)
if(n instanceof B.aI){q=n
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
a0V(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a0V=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.Pn(s.r,30),$async$a0V)
case 7:r=e
if(s.as){x=1
break}p=B.a0(s.e,y.I)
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
return B.j($async$a0V,w)},
Gf(d){return this.bHp(d)},
bHp(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$Gf=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.S)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kY(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.ar(q,new A.bf6(),y._).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.bHm(B.a([n],y.s)),$async$Gf)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.K(i)
B.dX().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Gf,w)},
a0Z(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a0Z=B.f(function(d,e){if(d===1){t.push(e)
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
return B.c(r.a.bHl(!0),$async$a0Z)
case 7:$.nQ().acn()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.ar(p,new A.bf5(),B.f_(p).j("ar<1>")).gT(0)}throw j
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
return B.j($async$a0Z,w)},
a_2(d){return this.bBL(d)},
bBL(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a_2=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.aj(q).j("ar<1>")
p=B.a0(new B.ar(q,new A.beW(d),p),p.j("T.E"))
s.e=p
s.f=new B.ar(p,new A.beX(),B.aj(p).j("ar<1>")).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.eH("DELETE","/api/v1/notifications/"+d.a),$async$a_2)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.beY(),B.f_(p).j("ar<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a_2,w)},
a_4(d){return this.bBM(d)},
bBM(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a_4=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.aj(q).j("ar<1>")
p=B.a0(new B.ar(q,new A.bf0(d),p),p.j("T.E"))
s.e=p
s.f=new B.ar(p,new A.bf1(),B.aj(p).j("ar<1>")).gT(0)
s.a_()
u=4
p=B.a0(d,B.w(d).c)
x=7
return B.c(s.a.bBJ(p),$async$a_4)
case 7:if(s.f===0)$.nQ().acn()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.ar(p,new A.bf2(),B.f_(p).j("ar<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a_4,w)},
a_3(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$a_3=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.aj(p).j("ar<1>")
o=B.a0(new B.ar(p,new A.beZ(),o),o.j("T.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bBK(!0),$async$a_3)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.bf_(),B.f_(o).j("ar<1>")).gT(0)}throw m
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
return B.j($async$a_3,w)},
a_0(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$a_0=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.CV
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bBI(!0),$async$a_0)
case 7:$.nQ().acn()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.ar(o,new A.beV(),B.f_(o).j("ar<1>")).gT(0)}throw n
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
return B.j($async$a_0,w)},
a8B(){var x,w,v
this.at=!0
$.NR.J(0,A.cLE())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.S)(x),++v)x[v].U()
D.d.a0(x)
$.av.kj(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a8B()
if($.YA===x)$.YA=null
x.eV()}}
A.aDh.prototype={}
A.tN.prototype={
Z(){return new A.aF5(null,null)}}
A.aF5.prototype={
geN(){var x,w=this,v=w.d
if(v===$){x=B.bp(null,C.aTt,null,1,null,w)
w.d!==$&&B.at()
w.d=x
v=x}return v},
a9(){this.ae()
this.a.toString
this.geN().kD(!0)},
bE(){this.cY()
this.ue()},
aP(d){this.b4(d)
this.a.toString},
ue(){var x,w,v=this,u=v.c
u.toString
x=B.iX(u)
v.a.toString
if(x){u=v.geN()
w=u.r
if(w!=null&&w.a!=null)u.aE()}else{u=v.geN()
w=u.r
if(!(w!=null&&w.a!=null))u.kD(!0)}},
l(){this.geN().l()
this.aSL()},
v(d){var x=null,w=this.a.c,v=w*2.4,u=B.iX(d),t=u?x:this.geN()
return new B.c7(B.aC(B.bR(x,x,!1,x,new A.aBV(t,w,this.a.d,t),D.a2,!1),v,v),x)}}
A.aBV.prototype={
au(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.e()
x=s}if(x==null)x=1
w=new B.d(e.a*0.5,e.b*0.5)
v=e.gey()*0.5
$.I()
s=B.q()
u=this.d
s.sN(new B.d4(D.z,0.5,D.l,t,0,B.a([u.i(0.24+0.3*x),u.i(0)],y.O),t,t).aB(B.cy(w,v)))
d.a5(w,v,s)
s=B.q()
s.r=u.gk()
d.a5(w,this.c*0.5*(0.92+0.08*x),s)},
bI(d){return d.c!==this.c||!d.d.q(0,this.d)||d.b!=this.b}}
A.abj.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc0())
x.a1$=null
x.a4()},
b6(){this.bg()
this.be()
this.c1()}}
A.a8o.prototype={
R(){return"_SliverAppVariant."+this.b}}
A.cc2.prototype={
gBs(){return this.dx},
grQ(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
Z7(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.grQ()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.grQ()-x
v=u}t=o.p3
A:{if(C.abw===t){u=o.c
break A}if(C.cnD===t||C.cnE===t){u=v?1:0
u=B.K7(o.c,G.A1,D.e9,u)
break A}u=n}s=o.grQ()
r=Math.max(x,o.grQ()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bK(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a9,n):p
p=v?o.w:0
return B.cBx(E.fM(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
yH(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.q(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cI(this)+"(topPadding: "+D.c.aU(this.dy,1)+", bottomHeight: "+D.c.aU(this.k4,1)+", ...)"},
ga4p(){return this.ry},
ga4b(){return this.to}}
A.a0i.prototype={
Z(){return new A.aJb(null,null)}}
A.aJb.prototype={
bv1(){this.a.toString
var x=this.d=null
this.f=D.pp.o3(!1,!1)?C.bHF:x},
bv3(){this.a.toString
this.e=null},
a9(){this.ae()
this.bv1()
this.bv3()},
aP(d){this.b4(d)
this.a.toString},
v(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aH(a2,D.bK,a0).w.r.b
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
return B.amz(new F.Ho(new A.cc2(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.abw,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aNA.prototype={
b6(){this.bg()
this.be()
this.hg()},
l(){var x=this,w=x.b0$
if(w!=null)w.M(x.gh0())
x.b0$=null
x.a4()}}
var z=a.updateTypes(["~()","~(aP<p,@>)"])
A.coG.prototype={
$0(){return this.a},
$S:41}
A.coH.prototype={
$0(){return this.a.a},
$S:66}
A.coI.prototype={
$0(){return this.a},
$S:41}
A.ckz.prototype={
$2(d,e){return new B.aW(B.m(d),e,y.t)},
$S:6}
A.beT.prototype={
$1(d){return B.dX().$1("notification socket: "+B.m(d))},
$S:121}
A.beU.prototype={
$1(d){var x,w=!1
if(d===D.cz){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.j_(!0)},
$S:321}
A.bf3.prototype={
$1(d){return d.a!==this.a.a},
$S:44}
A.bf4.prototype={
$1(d){return!d.f},
$S:44}
A.bf7.prototype={
$1(d){return!d.f},
$S:44}
A.bf6.prototype={
$1(d){return!d.f},
$S:44}
A.bf5.prototype={
$1(d){return!d.f},
$S:44}
A.beW.prototype={
$1(d){return d.a!==this.a.a},
$S:44}
A.beX.prototype={
$1(d){return!d.f},
$S:44}
A.beY.prototype={
$1(d){return!d.f},
$S:44}
A.bf0.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:44}
A.bf1.prototype={
$1(d){return!d.f},
$S:44}
A.bf2.prototype={
$1(d){return!d.f},
$S:44}
A.beZ.prototype={
$1(d){return!d.f},
$S:44}
A.bf_.prototype={
$1(d){return!d.f},
$S:44}
A.beV.prototype={
$1(d){return!d.f},
$S:44};(function aliases(){var x=A.abj.prototype
x.aSL=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u
x(A,"cLE","d_I",0)
var u
w(u=A.Yz.prototype,"gbEQ","bER",1)
v(u,"gef","l",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.ju,[A.coG,A.coH,A.coI])
u(A.ckz,B.jV)
u(A.aDh,B.im)
u(A.Yz,A.aDh)
v(B.hq,[A.beT,A.beU,A.bf3,A.bf4,A.bf7,A.bf6,A.bf5,A.beW,A.beX,A.beY,A.bf0,A.bf1,A.bf2,A.beZ,A.bf_,A.beV])
v(B.a2,[A.tN,A.a0i])
v(B.a1,[A.abj,A.aNA])
u(A.aF5,A.abj)
u(A.aBV,B.mc)
u(A.a8o,B.jL)
u(A.cc2,F.O6)
u(A.aJb,A.aNA)
x(A.aDh,B.eI)
w(A.abj,B.c4)
w(A.aNA,B.fC)})()
B.jm(b.typeUniverse,JSON.parse('{"Yz":{"am":[],"eI":[]},"tN":{"a2":[],"l":[]},"aF5":{"a1":["tN"]},"aBV":{"am":[]},"a0i":{"a2":[],"l":[]},"aJb":{"a1":["a0i"]}}'))
var y=(function rtii(){var x=B.N
return{I:x("kY"),e:x("x<kY>"),O:x("x<b>"),d:x("x<jE<@>>"),s:x("x<p>"),t:x("aW<p,@>"),P:x("aP<p,@>"),f:x("aP<@,@>"),w:x("hH"),N:x("p"),_:x("ar<kY>"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a7I=new F.cR(54,54,27,null)
C.aTt=new B.aT(115e4)
C.tG=new B.D(14,10,14,0)
C.aWB=new B.D(16,8,16,6)
C.aXz=new B.D(9,4.5,9,4.5)
C.aXO=new B.D(5,0,5,0)
C.b1i=new B.ab(61974,"MaterialIcons",!1)
C.pa=new B.ab(61495,"MaterialIcons",!1)
C.Pr=new B.ab(63024,"MaterialIcons",!1)
C.b1U=new B.ab(63268,"MaterialIcons",!1)
C.us=new B.ab(983079,"MaterialIcons",!1)
C.PL=new B.ab(983082,"MaterialIcons",!1)
C.Px=new B.ab(63239,"MaterialIcons",!1)
C.boY=x(["actor","fromUser","user","sender"],y.s)
C.CV=x([],y.e)
C.btp=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bDq={room:0,post:1}
C.bzX=new B.aY(C.bDq,["roomId","postId"],B.N("aY<p,p>"))
C.aV_=new B.D(11,11,11,11)
C.bHF=new F.bgb(1/0)
C.EQ=new B.bH(3.5,null,null,null)
C.qn=new B.bH(4.5,null,null,null)
C.abw=new A.a8o(0,"small")
C.cnD=new A.a8o(1,"medium")
C.cnE=new A.a8o(2,"large")})();(function staticFields(){$.YA=null})()};
(a=>{a["aJzOAEv0Qdza9SsusSYfPmd1bPQ="]=a.current})($__dart_deferred_initializers__);