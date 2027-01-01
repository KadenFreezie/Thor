#!/bin/bash
S=/tmp/finedetail/clips; i=$1; f="$2"; set="$3"
I="crop=3840:2160,format=yuv420p"; C="crop=1920:1080"
n="noise=alls=5:allf=t"
fc="[0:v]$I,split=10[a][b][c][d][e][f][g][h][i][j];\
[a]$C[real];[b]gblur=0.55,$C[realsoft];[c]$n,$C[realnoise];\
[d]scale=1920:1080:flags=area,$n,scale=3840:2160:flags=bicubic,$C[up1080bic];\
[e]scale=1920:1080:flags=lanczos,scale=3840:2160:flags=lanczos,unsharp=5:5:0.8,$C[up1080sharp];\
[f]scale=1920:1080:flags=area,scale=3840:2160:flags=bilinear,$C[up1080bil];\
[g]scale=1920:1080:flags=lanczos,scale=3840:2160:flags=spline,$n,$C[up1080noise];\
[h]scale=2560:1440:flags=lanczos,scale=3840:2160:flags=lanczos,$C[up1440];\
[i]scale=1280:720:flags=lanczos,scale=3840:2160:flags=bicubic,$C[up720];\
[j]scale=3200:1800:flags=lanczos,scale=3840:2160:flags=lanczos,$C[up1800]"
for q in 20 27; do a=(); for v in real realsoft realnoise up1080bic up1080sharp up1080bil up1080noise up1440 up720 up1800; do a+=(-map "[$v]" -frames:v 1 -c:v libx265 -preset superfast -x265-params "log-level=none:pools=none:frame-threads=1:crf=$q" -f hevc "$S/out/$set-$i-$v-$q.hevc"); done
ffmpeg -v error -nostdin -y -i "$f" -filter_complex "$fc" "${a[@]}" 2>/dev/null; done
for q in 20 27; do for v in real realsoft realnoise up1080bic up1080sharp up1080bil up1080noise up1440 up720 up1800; do ffmpeg -v error -nostdin -y -i $S/out/$set-$i-$v-$q.hevc -pix_fmt gray -f rawvideo $S/y/$set-$i-$v-$q.y 2>/dev/null; done; done
