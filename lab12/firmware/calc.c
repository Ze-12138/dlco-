// Recursive descent with bounded nesting and checked signed arithmetic.
#include <stdint.h>
#include <limits.h>
typedef struct { const char *p, *error; } Parser;
static char peek(Parser *s) {
    while(*s->p==' ' || *s->p=='\t') ++s->p;
    return *s->p;
}
static int fail(Parser *s,const char *what) {
    if(!s->error) s->error=what;
    return 0;
}
static int expr(Parser *s,unsigned depth);
static int atom(Parser *s,unsigned depth) {
    int minus=0;
    while(peek(s)=='+' || peek(s)=='-') minus^=*s->p++=='-';
    if(peek(s)=='(') {
        if(depth>=16) return fail(s,"nesting too deep");
        ++s->p;
        int n=expr(s,depth+1);
        if(peek(s)!=')') return fail(s,"expected )");
        ++s->p;
        if(minus && n==INT_MIN) return fail(s,"overflow");
        return minus ? -n : n;
    }
    if(peek(s)<'0' || *s->p>'9') return fail(s,"expected number");
    unsigned v=0;
    while(*s->p>='0' && *s->p<='9') {
        unsigned d=*s->p++-'0';
        if(v>214748364u || (v==214748364u && d>7u+minus)) return fail(s,"overflow");
        v=v*10+d;
    }
    if(v==2147483648u) return INT_MIN;
    return minus ? -(int)v : (int)v;
}
static int term(Parser *s,unsigned depth) {
    int n=atom(s,depth);
    while(!s->error) {
        char op=peek(s);
        if(op!='*' && op!='/' && op!='%') break;
        ++s->p;
        int rhs=atom(s,depth);
        if(s->error) break;
        if(op=='*') {
            if(__builtin_mul_overflow(n,rhs,&n)) return fail(s,"overflow");
        } else {
            if(!rhs) return fail(s,"division by zero");
            if(n==INT_MIN && rhs==-1) return fail(s,"overflow");
            n=op=='/' ? n/rhs : n%rhs;
        }
    }
    return n;
}
static int expr(Parser *s,unsigned depth) {
    int n=term(s,depth);
    while(!s->error) {
        char op=peek(s);
        if(op!='+' && op!='-') break;
        ++s->p;
        int rhs=term(s,depth);
        if(s->error) break;
        if(op=='+' ? __builtin_add_overflow(n,rhs,&n) : __builtin_sub_overflow(n,rhs,&n))
            return fail(s,"overflow");
    }
    return n;
}
const char *calculate(const char *text,int *result) {
    Parser s={text,0};
    *result=expr(&s,0);
    if(peek(&s)) fail(&s,"unexpected token");
    return s.error;
}
