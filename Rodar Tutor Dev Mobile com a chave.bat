@echo off
title Tutor Dev Mobile
cd /d "%~dp0assistente_ia_v2"
if exist chave_gemini.env goto temchave
echo Cole a sua chave do Gemini (Google AI Studio) e pressione Enter:
set /p GKEY=
if "%GKEY%"=="" goto semchave
>chave_gemini.env echo GEMINI_API_KEY=%GKEY%
set GKEY=
:temchave
call flutter pub get
call flutter run -d chrome --dart-define-from-file=chave_gemini.env
pause
exit /b 0
:semchave
echo Nenhuma chave informada.
pause
