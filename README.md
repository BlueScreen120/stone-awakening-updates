# StoneAwakening Updates

Публичный репозиторий обновлений лаунчера **StoneAwakening** (Minecraft 1.21.1 / NeoForge).

- Исходники и релизы лаунчера: <https://github.com/BlueScreen120/stone-awakening-launcher>
- Манифест для лаунчера (только чтение):
  <https://raw.githubusercontent.com/BlueScreen120/stone-awakening-updates/main/manifest.json>

## Как это работает

| Файл / папка | Назначение |
|---|---|
| `server-files/` | Серверные моды, конфиги, kubejs, resourcepacks, shaderpacks, defaultconfigs |
| `launcher-release.json` | Последний релиз лаунчера: версия, ссылка на установщик, SHA-256, размер, заметки, `minVersion` |
| `manifest.json` | Итоговый манифест для лаунчера — **генерируется автоматически**, руками не редактируется |
| `scripts/build-manifest.ps1` | Проверка `server-files/`, расчёт SHA-256/размеров и сборка `manifest.json` |
| `scripts/sync-launcher-release.ps1` | Получение последнего GitHub Release лаунчера и обновление `launcher-release.json` |
| `.github/workflows/publish-manifest.yml` | Автоматическая сборка манифеста |
| `.gitattributes` | Отключает преобразование переводов строк (CRLF/LF), чтобы SHA-256 и размер файлов совпадали с байтами, которые отдаёт `raw.githubusercontent.com` |

### Обновление серверных модов

1. Измените файлы в `server-files/` — через `git push` или прямо на сайте GitHub
   (**Add file → Upload files**, **Delete file**).
2. Workflow **Publish manifest** автоматически:
   - проверит разрешённые папки, имена файлов, целостность `.jar`/`.zip`, размер до 100 МБ и отсутствие `.disabled`;
   - посчитает SHA-256 и размер каждого файла;
   - соберёт `manifest.json`, где ссылки на файлы привязаны к SHA коммита
     (`raw.githubusercontent.com/.../<commit>/server-files/...`) — файлы неизменяемы, кэш CDN не мешает;
   - закоммитит `manifest.json` обратно в `main`.
3. Если проверка не прошла, workflow падает, а `manifest.json` остаётся прежним — у игроков
   продолжает работать старая версия файлов.
4. Новая версия лаунчера для обновления модов **не нужна**.

**Откат:** сделайте revert коммита с изменениями в `server-files/` (или верните файлы вручную и
запушьте) — workflow пересоберёт манифест. Старые файлы по прежним commit SHA остаются доступны.

Не удаляйте `.gitattributes` (правило `* -text`): без него git на Windows-раннере GitHub Actions может
преобразовать LF в CRLF при checkout, и SHA-256/размер текстового файла в манифесте перестанут
совпадать с байтами, которые отдаёт `raw.githubusercontent.com`.

### Обновление лаунчера

1. В репозитории `stone-awakening-launcher` поднимите версию в `pom.xml` (например, `1.0.2`),
   закоммитьте и создайте тег:
   ```powershell
   git tag v1.0.2
   git push origin v1.0.2
   ```
2. Workflow **Release** в `stone-awakening-launcher` проверит совпадение версии с тегом,
   прогонит тесты, соберёт установщик, опубликует GitHub Release с
   `StoneAwakening-Setup-1.0.2.exe` и `SHA256SUMS.txt`.
3. Этот репозиторий подхватит релиз автоматически:
   - по `repository_dispatch` (мгновенно, если в `stone-awakening-launcher` добавлен секрет
     `UPDATES_REPO_TOKEN` — fine-grained PAT с доступом к этому репозиторию, `Contents: Read and write`);
   - либо по расписанию каждые 15 минут (работает и без секретов).
4. `sync-launcher-release.ps1` обновляет `launcher-release.json`, после чего пересобирается
   `manifest.json` с новой `launcherVersion`, `launcherSha256`, `launcherSize` и заметками.

Лаунчер у игроков при следующем запуске увидит новую версию, скачает установщик с проверкой
SHA-256 и тихо установит его в `%APPDATA%\StoneAwakening`.

**Обязательное обновление:** отредактируйте `launcher-release.json` на сайте GitHub и укажите
`"minVersion": "1.0.2"` (версия, с которой обязателен переход). Workflow пересоберёт манифест с
`minLauncherVersion`, и у лаунчеров старее этой версии кнопки «Позже» не будет.

## Ручной запуск

Actions → **Publish manifest** → **Run workflow** — пересобрать манифест и подтянуть свежий релиз
лаунчера вручную (например, сразу после публикации релиза, не дожидаясь расписания).

## Безопасность

- Лаунчер скачивает файлы только по `https://`, сверяет SHA-256 и размер каждого файла и установщика.
- Ссылки на серверные файлы привязаны к commit SHA и не меняются задним числом.
- В этом репозитории нет секретов и паролей.
