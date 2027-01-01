#!/bin/bash
S=/tmp/finedetail/clips; i=$1; f="$2"; set=$3; o=$S/hd
n="noise=alls=5:allf=t"; U="1920:1080"; C="crop=1344:640"
V=(real reallan realsoft realnoise real1440 realint up720bic up720sharp up720bil up720noise up720int up576 up480 up900)
fc="[0:v]crop=3648:2052:'min(iw-ow,n*8)':0,format=yuv420p,split=4[a][b][c][d];\
[a]select='eq(n,0)',split=5[a1][a2][a3][a4][a5];\
[a1]scale=$U:flags=area,$C[real];[a2]scale=$U:flags=lanczos,$C[reallan];[a3]scale=$U:flags=area,gblur=0.5,$C[realsoft];[a4]scale=$U:flags=area,$n,$C[realnoise];[a5]scale=1440:1080:flags=lanczos,scale=$U:flags=bicubic,$C[real1440];\
[b]scale=$U:flags=area,interlace=lowpass=linear,bwdif=0,select='eq(n,1)',$C[realint];\
[d]scale=1280:720:flags=area,scale=$U:flags=bicubic,interlace=lowpass=linear,bwdif=0,select='eq(n,1)',$C[up720int];\
[c]select='eq(n,0)',split=7[c1][c2][c3][c4][c5][c6][c7];\
[c1]scale=1280:720:flags=area,$n,scale=$U:flags=bicubic,$C[up720bic];[c2]scale=1280:720:flags=lanczos,scale=$U:flags=lanczos,unsharp=5:5:0.8,$C[up720sharp];[c3]scale=1280:720:flags=area,scale=$U:flags=bilinear,$C[up720bil];[c4]scale=1280:720:flags=lanczos,scale=$U:flags=spline,$n,$C[up720noise];\
[c5]scale=1024:576:flags=lanczos,scale=$U:flags=bicubic,$C[up576];[c6]scale=854:480:flags=lanczos,scale=$U:flags=bicubic,$C[up480];[c7]scale=1600:900:flags=lanczos,scale=$U:flags=lanczos,$C[up900]"
for q in 20 27; do a=(); for v in ${V[@]}; do a+=(-map "[$v]" -frames:v 1 -c:v libx264 -threads 1 -preset veryfast -crf $q -f h264 "$o/$set-$i-$v-$q.h264"); done
ffmpeg -v error -nostdin -y -threads 1 -loop 1 -framerate 50 -t 0.12 -i "$f" -filter_complex "$fc" "${a[@]}"
for v in ${V[@]}; do ffmpeg -v error -nostdin -y -i "$o/$set-$i-$v-$q.h264" -pix_fmt gray -f rawvideo "$o/$set-$i-$v-$q.y" && rm "$o/$set-$i-$v-$q.h264"; done; done
