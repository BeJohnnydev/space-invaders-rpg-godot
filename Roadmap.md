# Roadmap — Space Invaders RPG (Android / Godot 4.8)

Estado base: `main` en `96d8825` (`chore(rendering): use gl_compatibility for Android Adreno stability`), tras integrar `fe21335` (Fase 3 UI wiring) y purgar `phase3_tscn_wiring_audit`.

## Fase 0 — Base y Fase 3 UI Wiring (Completada)
- [x] Cableado de `HUD.tscn`, `UpgradeSelector.tscn`, `Main.tscn` y `UpgradeSelector.gd` (`fe21335`)
- [x] Auditoría con `REVIEW_AGENT.md` (`APPROVED`) y fusión a `main`
- [x] Prueba en dispositivo real por USB (`adb install -r`) en *portrait* `1080x1920`
- [x] Diagnóstico y corrección de artefactos Vulkan `Forward Mobile` en Adreno cambiando a `gl_compatibility` (`96d8825`)
- [x] Limpieza de *worktrees* y ramas auxiliares de la auditoría

## Fase 1 — Estabilidad y deuda técnica inmediata
- [ ] Añadir `ShootTimer` en `Player.tscn` para eliminar el `WARNING` de `_setup_shoot_timer` en `logcat`
- [ ] Revisar `.gitignore` para excluir binarios temporales de `exports/` (`debug.apk`, `debug.apk.idsig`) si no se desean versionar
- [ ] Validar ciclo de vida en Android (minimizar, bloqueo de pantalla, pausa automática y recuperación táctil)

## Fase 2 — Audio y sensaciones de juego (*Juice*)
- [ ] Implementar `AudioManager.gd` (Autoload) con *pooling* ligero de canales, mute y control de volumen
- [ ] Añadir SFX de disparo, impacto, explosión, *level-up*, selección de mejora y daño
- [ ] Añadir *hit-flash* blanco, *screen shake* sutil y partículas ligeras de impacto
- [ ] Evaluar vibración háptica corta (`Input.vibrate_handheld`) en daño o subida de nivel

## Fase 3 — Bucle de juego completo
- [ ] Crear `MainMenu.tscn` con *Play*, récord (`Best Wave / Level`), ajustes básicos y salida
- [ ] Crear `GameOver.tscn` con resumen de partida, aviso de nuevo récord, *Retry* (`reset_run()`) y *Menu*
- [ ] Añadir botón de pausa en el `HUD` y manejo de `NOTIFICATION_WM_GO_BACK_REQUEST` en Android

## Fase 4 — Arte, UI y legibilidad móvil
- [ ] Sustituir *placeholders* por *sprites* finales (sin *mipmaps* innecesarios en *pixel art*)
- [ ] Ajustar *safe areas* superiores del `HUD` para *notch* / *punch-hole* y separar visualmente `UpgradeSelector` de la nave
- [ ] Añadir iconos en las 3 opciones de `UpgradeSelector`

## Fase 5 — Progresión RPG, persistencia y release
- [ ] Ampliar mejoras (multidisparo, perforación, escudo, velocidad, imán de XP, crítico)
- [ ] Añadir variantes de enemigos y oleadas con mayor ritmo
- [ ] Verificar persistencia en `user://` (récords, audio, progreso)
- [ ] Preparar icono adaptativo, *splash*, nombre de paquete, *keystore* (`.jks`) y prueba de **AAB** firmado

## Fase 6 — Historia cómica y jefe final
- [ ] Definir identidad narrativa: **gatos espaciales** vs. **animales invasores del espacio** en clave de comedia
- [ ] Crear `DialogueBox.tscn` / `DialogueManager` (caja inferior, retrato, hablante, *tap* para avanzar/saltar, pausa limpia)
- [ ] Escribir diálogos cortos antes de oleadas clave (p. ej. oleada 3, 6 y previa al jefe)
- [ ] Diseñar **jefe final** con fases, patrones telegrafiados, barra de vida en el `HUD` y réplicas cómicas