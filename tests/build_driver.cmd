@echo off
setlocal
pushd "%~dp0..\resultados"
cl /nologo /W3 /O2 /Fe:demo.exe ..\driver\novagl.c ..\driver\demo.c || exit /b 1
demo.exe scene.bin || exit /b 1
cl /nologo /W3 /O2 /Fe:test_driver.exe ..\driver\novagl.c ..\tests\test_driver.c || exit /b 1
test_driver.exe || exit /b 1
python ..\driver\image.py scene.bin ..\driver\cubo.png || exit /b 1
python ..\tests\packet.py || exit /b 1
popd
