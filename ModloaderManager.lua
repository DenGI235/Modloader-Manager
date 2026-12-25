script_name('Modloader Manager')
script_author('DenGI235')
script_version('1.0')
script_description('Меню модов ModLoader с 3D-просмотром: F9 или /mods')

--[[
    Дополнение к ModLoader, а не замена ему.

    ModLoader сам следит за файлом modloader\modloader.ini и перечитывает его на ходу
    (AutoRefresh = true в modloader\.data\config.ini). Скрипт правит в этом файле только
    списки IgnoreMods / IncludeMods и Priority, остальное делает сам ModLoader.
    Модели и текстуры для просмотра читаются прямо с диска, поэтому видно и выключенные моды.
    Если из мода выбраны не все модели, у лишних файлов к имени дописано «.off»: такие ModLoader пропускает.

    То, что ModLoader сам подхватывает только после перезапуска игры, скрипт обновляет в памяти игры (таблица Apply).
    Адреса верны для gta_sa.exe 1.0 US. Перед каждым вмешательством сверяются байты игры, ModLoader и CLEO:
    если версия другая, обновление на ходу отключается, и мод применится после перезапуска.
    Файлы модов считаются недоверенными: размеры и номера внутри них проверяются до чтения и до передачи игре.
]]

local ffi   = require 'ffi'
local bit   = require 'bit'
local lfs, imgui, encoding = (function()
    local got, lost = {}, {}
    for i, name in ipairs({ 'lfs', 'mimgui', 'encoding' }) do
        local ok, r = pcall(require, name)
        if ok then got[i] = r else lost[#lost + 1] = name; print('[Modloader Manager] ' .. tostring(r)) end
    end
    if #lost == 0 then return got[1], got[2], got[3] end
    local names = table.concat(lost, ', ')
    local text = ('Modloader Manager не запущен. Нет библиотек: ' .. names .. '. Положи их в папку moonloader\\lib'):gsub('[\208\209][\128-\191]', function(c)  -- utf-8 -> cp1251
        local a, b = c:byte(1, 2)
        return string.char((a - 192) * 64 + b - 128 - 0x410 + 0xC0)
    end)
    function main()  -- меню нет, зато игрок узнает почему
        print('[Modloader Manager] ' .. text)
        for _ = 1, 600 do
            local ok, chat = pcall(function() return isSampLoaded() and isSampfuncsLoaded() and isSampAvailable() end)
            if ok and chat then sampAddChatMessage(text, 0xFFB547); return end
            wait(100)
        end
        if printStringNow then printStringNow('Modloader Manager: no ' .. names, 8000) end
    end
end)()
if not encoding or not imgui or not lfs then return end
encoding.default = 'CP1251'
local u8 = encoding.UTF8

local floor, max, min, sqrt, sin, cos, abs = math.floor, math.max, math.min, math.sqrt, math.sin, math.cos, math.abs
local band, bor, rshift, lshift = bit.band, bit.bor, bit.rshift, bit.lshift

local GAME   = getGameDirectory()
local MLDIR  = GAME .. '\\modloader'
local MLINI  = MLDIR .. '\\modloader.ini'
local MLLOG  = MLDIR .. '\\modloader.log'
local CFGDIR = getWorkingDirectory() .. '\\config\\ModMenu'
local CFG    = CFGDIR .. '\\settings.ini'

local function log(s) print('[Modloader Manager] ' .. s) end
local function now() return os.clock() end
local function show(s) return u8(s) end  -- имена файлов (cp1251) -> текст меню (utf-8)

------------------------------------------------------------------------ настройки
local cfg = { key = 0x78, spin = true, volume = 60, mine = false, lite = false, sort = 'name', dev = false, lang = 'ru', fav = {} }  -- F9; mine: моды на оружие видны только на своём персонаже

-- Язык меню. Текст в коде русский, L'текст' отдаёт перевод, если выбран английский. Нет перевода — останется русский.
-- Записи в moonloader.log не переводятся
local L = setmetatable({}, { __call = function(t, s) return cfg.lang == 'en' and t.en[s] or s end })
L.en = {
    ['Не удаляю: Корзина Windows выключена или мод в неё не поместится'] = 'Not deleting: the Recycle Bin is off or the mod does not fit in it',
    ['Приоритет не задать: в имени мода есть «;» или «=». Переименуй его'] = 'Cannot set the priority: the mod name contains ";" or "=". Rename it',
    ['модель слишком большая'] = 'the model is too large',
    ['слишком большая'] = 'too large',
    ['не хватает памяти'] = 'not enough memory',
    ['не открывается '] = 'cannot open ',
    ['это не TXD'] = 'this is not a TXD',
    ['модель не для ПК'] = 'this model is not for PC',
    ['файл модели повреждён или защищён'] = 'the model file is damaged or protected',
    ['в файле нет модели'] = 'no model in the file',
    ['в модели нет видимых частей'] = 'the model has no visible parts',
    ['в модели нет треугольников'] = 'the model has no triangles',
    ['палитра'] = 'palette',
    ['картинка обрезана'] = 'the picture is cut off',
    ['Не найден modloader\\modloader.ini'] = 'modloader\\modloader.ini not found',
    ['Профиль «'] = 'Profile "',
    ['» лежит не в modloader.ini, такие профили меню не меняет'] = '" is not in modloader.ini, the menu does not change such profiles',
    ['Мешает маска «'] = 'Blocked by the mask "',
    ['» в modloader.ini'] = '" in modloader.ini',
    ['9mm с глушителем'] = 'Silenced 9mm',
    ['Огнемёт'] = 'Flamethrower',
    ['Граната'] = 'Grenade',
    ['Слезоточивый газ'] = 'Tear Gas',
    ['Молотов'] = 'Molotov',
    ['Взрывчатка'] = 'Satchel Charge',
    ['Детонатор'] = 'Detonator',
    ['Баллончик'] = 'Spray Can',
    ['Огнетушитель'] = 'Fire Extinguisher',
    ['Фотоаппарат'] = 'Camera',
    ['Парашют'] = 'Parachute',
    ['Кастет'] = 'Brass Knuckles',
    ['Клюшка'] = 'Golf Club',
    ['Дубинка'] = 'Nightstick',
    ['Нож'] = 'Knife',
    ['Бита'] = 'Baseball Bat',
    ['Лопата'] = 'Shovel',
    ['Кий'] = 'Pool Cue',
    ['Катана'] = 'Katana',
    ['Бензопила'] = 'Chainsaw',
    ['Трость'] = 'Cane',
    ['Цветы'] = 'Flowers',
    ['Все'] = 'All',
    ['Оружие'] = 'Weapons',
    ['Скины'] = 'Skins',
    ['Транспорт'] = 'Vehicles',
    ['Эффекты'] = 'Effects',
    ['Интерфейс'] = 'Interface',
    ['Мир'] = 'World',
    ['Звуки'] = 'Sounds',
    ['Прочее'] = 'Other',
    ['Фист'] = 'Fist',
    ['Прицел'] = 'Crosshair',
    ['прицел'] = 'crosshair',
    ['фист'] = 'fist',
    ['фист и прицел'] = 'fist and crosshair',
    [' и '] = ' and ',
    [' из '] = ' of ',
    ['Звуки: '] = 'Sounds: ',
    ['Картинки: '] = 'Pictures: ',
    [' файл(ов)'] = ' file(s)',
    ['Папка modloader не найдена'] = 'The modloader folder was not found',
    ['слишком длинный путь к '] = 'the path is too long: ',
    [', сократи имена папок на '] = ', shorten the folder names by ',
    [' зн.'] = ' characters',
    ['файл '] = 'file ',
    [' пустой или повреждён'] = ' is empty or damaged',
    [' больше 128 МБ, игра столько не прочитает'] = ' is over 128 MB, the game cannot read that much',
    ['Эта анимация сменится только после перезапуска игры'] = 'This animation will change only after a game restart',
    ['Анимация сменилась'] = 'The animation has changed',
    ['Анимация сейчас проигрывается: сменится, как только закончится'] = 'The animation is playing now, it will change as soon as it ends',
    ['Windows не дала читать картинки'] = 'Windows did not let the menu read pictures',
    ['формат'] = 'format',
    ['формат картинки не подходит'] = 'unsupported picture format',
    ['слишком длинный путь'] = 'the path is too long',
    ['Windows не умеет открывать webp, пересохрани в png'] = 'Windows cannot open webp, save it as png',
    ['картинка не читается'] = 'cannot read the picture',
    ['размер картинки '] = 'picture size ',
    ['размер'] = 'size',
    ['не записать временный файл'] = 'cannot write a temporary file',
    ['игра не приняла картинку'] = 'the game did not accept the picture',
    ['Фист и прицел не сменить: другая версия игры или их рисует другой скрипт'] = 'Cannot change the fist and crosshair: different game version, or another script draws them',
    ['Не удалось записать выбор в папку мода'] = 'Could not save the choice to the mod folder',
    ['Не удалось записать modloader.ini'] = 'Could not write modloader.ini',
    ['Готово'] = 'Done',
    ['Сохранено, но AutoRefresh выключен: сработает после перезапуска игры'] = 'Saved, but AutoRefresh is off: it will work after a game restart',
    ['Отправлено в ModLoader'] = 'Sent to ModLoader',
    ['ModLoader применяет изменения...'] = 'ModLoader is applying the changes...',
    ['Часть файлов ModLoader сменит только после перезапуска игры'] = 'ModLoader will change some files only after a game restart',
    ['Настройки сохранены, но ответа ModLoader в логе нет'] = 'Settings are saved, but the log has no reply from ModLoader',
    ['Не включаю: '] = 'Not turning on: ',
    ['Включён: '] = 'Turned on: ',
    ['Выключен: '] = 'Turned off: ',
    ['. Файл '] = '. File ',
    [' похож на недокачанный'] = ' looks partly downloaded',
    ['Подожди секунду: ModLoader ещё применяет прошлое изменение'] = 'Wait a second: ModLoader is still applying the last change',
    ['. Не удалось: '] = '. Failed: ',
    ['Не получилось: мешают маски в modloader.ini или повреждённые файлы'] = 'Failed: masks in modloader.ini or damaged files are in the way',
    ['Все моды уже '] = 'All mods are already ',
    ['включены'] = 'on',
    ['выключены'] = 'off',
    ['Включено модов: '] = 'Mods turned on: ',
    ['Выключено модов: '] = 'Mods turned off: ',
    ['У другого мода приоритет 100: уменьши его, иначе не перекрыть'] = 'Another mod has priority 100: lower it, or this one cannot override it',
    ['Стоит: '] = 'Active: ',
    [' (выключено других: '] = ' (others turned off: ',
    ['Применяю...'] = 'Applying...',
    ['Мод выключен. Перезапусти игру и повтори'] = 'The mod is off. Restart the game and try again',
    ['ModLoader не ответил, поэтому файлы не тронуты'] = 'ModLoader did not reply, so the files were not touched',
    ['Файлы мода заняты игрой. Выключи его, перезапусти игру и повтори'] = 'The game is using the mod files. Turn the mod off, restart the game and try again',
    ['Не получилось, подробности в moonloader.log'] = 'Failed, see moonloader.log for details',
    ['Имя не может быть пустым'] = 'The name cannot be empty',
    ['В имени нельзя использовать \\ / : * ? " < > | ; = и буквы, которых нет в русском и английском'] = 'The name cannot contain \\ / : * ? " < > | ; = or letters that are not Russian or English',
    ['Имя не может начинаться с точки: такие папки ModLoader не видит'] = 'The name cannot start with a dot: ModLoader does not see such folders',
    ['Имя не может кончаться точкой'] = 'The name cannot end with a dot',
    ['Папка с таким именем уже есть'] = 'A folder with this name already exists',
    ['Слишком длинное имя: путь к файлам мода не поместится'] = 'The name is too long for the paths of the mod files',
    ['Переименован: '] = 'Renamed: ',
    ['Не удалось переименовать: папка открыта в другой программе или такое имя занято'] = 'Could not rename: the folder is open in another program or the name is taken',
    ['Выбери хотя бы одну модель'] = 'Choose at least one model',
    [': включено '] = ': turned on ',
    ['Включён целиком: '] = 'Fully turned on: ',
    ['Не удалось переключить модели: файл '] = 'Could not switch the models: file ',
    [' занят'] = ' is in use',
    ['Папка не найдена: '] = 'Folder not found: ',
    ['Windows не открыла проводник'] = 'Windows did not open Explorer',
    ['Мод выключен. Перезапусти игру и удали его ещё раз'] = 'The mod is off. Restart the game and delete it again',
    ['ModLoader не ответил, поэтому мод выключен, но не удалён'] = 'ModLoader did not reply, so the mod is off but not deleted',
    ['Мод ещё занят игрой. Он выключен: перезапусти игру и удали его ещё раз'] = 'The game is still using the mod. It is off: restart the game and delete it again',
    ['Не удалось удалить полностью: '] = 'Could not delete completely: ',
    ['Удалён в Корзину: '] = 'Moved to the Recycle Bin: ',
    ['Приоритет '] = 'Priority ',
    ['игра'] = 'game',
    ['не нашлась модель '] = 'model not found: ',
    ['файл не читается'] = 'cannot read the file',
    ['это не wav'] = 'this is not a wav',
    ['такой формат wav меню не играет'] = 'the menu cannot play this wav format',
    ['звук длиннее 10 минут'] = 'the sound is longer than 10 minutes',
    ['Windows не смогла его проиграть'] = 'Windows could not play it',
    ['Не проиграть '] = 'Cannot play ',
    ['Любимые'] = 'Favorites',
    ['Режим для слабых ПК: модели не показываются'] = 'Low-end PC mode: models are not shown',
    ['нет места для картинки'] = 'no room for the picture',
    ['устройство занято'] = 'the device is busy',
    ['Загрузка...'] = 'Loading...',
    ['Убрать из любимых'] = 'Remove from favorites',
    ['Добавить в любимые'] = 'Add to favorites',
    ['нужен перезапуск'] = 'restart needed',
    ['перекрыт другим модом'] = 'overridden by another mod',
    ['Какое оружие показывать'] = 'Which weapons to show',
    ['Всё оружие'] = 'All weapons',
    ['Первая страница'] = 'First page',
    ['Назад'] = 'Back',
    ['Ввести номер страницы'] = 'Enter a page number',
    ['Вперёд'] = 'Next',
    ['Последняя страница: '] = 'Last page: ',
    ['Порядок модов'] = 'Mod order',
    ['По имени'] = 'By name',
    ['Сначала включённые'] = 'Enabled first',
    ['Сначала новые'] = 'Newest first',
    ['Сначала тяжёлые'] = 'Largest first',
    ['Новая вкладка'] = 'New tab',
    ['Название вкладки'] = 'Tab name',
    ['Добавить'] = 'Add',
    ['Сохранить'] = 'Save',
    ['Напиши название вкладки'] = 'Enter a tab name',
    ['Такая вкладка уже есть: '] = 'This tab already exists: ',
    ['Вернуть «'] = 'Restore "',
    ['»##back'] = '"##back',
    ['Удалить вкладку##tabdel'] = 'Delete tab##tabdel',
    ['Удалить вкладку?'] = 'Delete the tab?',
    ['Вкладки «'] = 'The tab "',
    ['» больше не будет. Сами моды останутся: они перейдут в свои обычные вкладки или в «Прочее».'] = '" will be removed. The mods will stay: they will move to their usual tabs or to the last one.',
    ['Да##askyes'] = 'Yes##askyes',
    ['Нет##askno'] = 'No##askno',
    ['Настройки сброшены'] = 'Settings have been reset',
    ['Правая кнопка мыши: переименовать'] = 'Right click: rename',
    [' или удалить'] = ' or delete',
    ['\nПотяни, чтобы переставить'] = '\nDrag to reorder',
    ['Добавить вкладку'] = 'Add a tab',
    ['Переложить в «'] = 'Move to "',
    ['Перетащи на нужную вкладку'] = 'Drag it onto a tab',
    ['Теперь во вкладке «'] = 'Now in the tab "',
    ['»: '] = '": ',
    ['Поиск по названию мода или модели'] = 'Search by mod or model name',
    ['В папке modloader нет модов'] = 'There are no mods in the modloader folder',
    ['Любимых пока нет. Нажми на сердечко в углу карточки, и оружие появится здесь.'] = 'No favorites yet. Click the heart in the corner of a card and the weapon will appear here.',
    ['Здесь пусто. Перетащи сюда карточку мода из другой вкладки.'] = 'Nothing here. Drag a mod card here from another tab.',
    ['Здесь пусто. Включи в настройках режим разработчика и перетащи сюда моды.'] = 'Nothing here. Turn on developer mode in the settings and drag mods here.',
    ['Ничего не нашлось'] = 'Nothing found',
    ['Не показать: '] = 'Cannot show: ',
    ['модель: '] = 'model: ',
    ['текстура: '] = 'texture: ',
    ['Мышь: повернуть    Колесо: ближе    Двойной клик: сброс'] = 'Mouse: rotate    Wheel: zoom    Double click: reset',
    ['не читается'] = 'unreadable',
    ['Текстур нет'] = 'No textures',
    ['Какие картинки показывать'] = 'Which pictures to show',
    ['Все картинки'] = 'All pictures',
    ['%.2f с'] = '%.2f s',
    ['%.1f с'] = '%.1f s',
    [' убран'] = ' removed',
    ['Не получилось сменить картинку'] = 'Could not change the picture',
    ['. Включи мод, чтобы увидеть'] = '. Turn the mod on to see it',
    ['Нажми на картинку, чтобы сделать её фистом или прицелом'] = 'Click a picture to make it the fist or the crosshair',
    ['Картинка не читается'] = 'Cannot read the picture',
    ['Убрать фист'] = 'Remove fist',
    ['Сделать фистом'] = 'Use as fist',
    ['Убрать прицел'] = 'Remove crosshair',
    ['Сделать прицелом'] = 'Use as crosshair',
    ['Подожди, ModLoader ещё применяет прошлые изменения'] = 'Wait, ModLoader is still applying the last changes',
    ['webp: нужен png'] = 'webp: png needed',
    ['Любимых пока нет. Нажми на сердечко в углу картинки, и она появится здесь.'] = 'No favorites yet. Click the heart in the corner of a picture and it will appear here.',
    ['Моделей и текстур в моде нет'] = 'This mod has no models or textures',
    ['Найти в моде: ID или название'] = 'Find in the mod: ID or name',
    ['Все##selall'] = 'All##selall',
    ['Отметить все модели, которые видны в списке'] = 'Check all models visible in the list',
    ['Снять##selnone'] = 'None##selnone',
    ['Снять галочки со всех моделей, которые видны в списке'] = 'Uncheck all models visible in the list',
    ['Сохранить (Enter)'] = 'Save (Enter)',
    ['Не менять (Esc)'] = 'Cancel (Esc)',
    ['Переименовать папку мода'] = 'Rename the mod folder',
    ['Выбери мод слева'] = 'Choose a mod on the left',
    ['Модель'] = 'Model',
    ['Текстуры'] = 'Textures',
    ['Звуки  '] = 'Sounds  ',
    ['Картинки  '] = 'Pictures  ',
    ['Вращать'] = 'Rotate',
    ['Громкость: %d'] = 'Volume: %d',
    ['Только эта##only'] = 'Only this##only',
    ['Оставить галочку только на этой модели'] = 'Keep only this model checked',
    ['Отмечено '] = 'Checked ',
    ['. Остальные останутся в папке мода, но работать не будут. Нажми кнопку ниже, чтобы применить.'] = '. The rest will stay in the mod folder but will not work. Press the button below to apply.',
    ['ModLoader не смог сменить эти файлы на ходу. Перезапусти игру.'] = 'ModLoader could not change these files while the game is running. Restart the game.',
    ['Полностью перекрыт'] = 'Fully overridden',
    ['Частично перекрыт ('] = 'Partly overridden (',
    [' модом «'] = ' by the mod "',
    ['»: у того выше приоритет.'] = '": it has a higher priority.',
    ['Выключен. Сейчас на его месте «'] = 'Off. Its place is taken by "',
    ['».'] = '".',
    ['Перейти к нему##jump'] = 'Go to it##jump',
    ['Открыть мод, который сейчас действует: «'] = 'Open the mod that is active now: "',
    ['»'] = '"',
    ['Внутри есть программа (.'] = 'There is a program inside (.',
    ['). ModLoader запускает её без проверки: включай, только если доверяешь автору этой программы (.'] = '). ModLoader runs it without any checks: turn it on only if you trust the author of this program (.',
    ['Файлов: %d,  %.1f МБ'] = 'Files: %d,  %.1f MB',
    ['Применить'] = 'Apply',
    ['Выключить'] = 'Turn off',
    ['Включить'] = 'Turn on',
    ['Оставить только этот##solo'] = 'Keep only this one##solo',
    ['Включит этот мод и выключит другие, которые меняют те же файлы.\nЕсли тот же файл есть в большой сборке, сборка останется, а этот мод встанет выше.'] = 'Turns this mod on and turns off others that change the same files.\nIf a big pack has the same file, the pack stays and this mod goes above it.',
    ['Приоритет: %d'] = 'Priority: %d',
    ['Если два включённых мода меняют один файл, работает тот, у кого число больше'] = 'If two enabled mods change the same file, the one with the higher number wins',
    ['Удалить##del'] = 'Delete##del',
    ['Убрать папку мода в Корзину. Сначала скрипт спросит подтверждение.'] = 'Move the mod folder to the Recycle Bin. You will be asked to confirm first.',
    ['Вы уверены?'] = 'Are you sure?',
    ['Мод «'] = 'The mod "',
    ['» будет удалён.'] = '" will be deleted.',
    ['Файлов: %d,  %.1f МБ. Папка уйдёт в Корзину Windows.'] = 'Files: %d,  %.1f MB. The folder will go to the Windows Recycle Bin.',
    ['Да##yes'] = 'Yes##yes',
    ['Нет##no'] = 'No##no',
    ['Папка ModLoader'] = 'ModLoader folder',
    ['Открыть папку в проводнике'] = 'Open the folder in Explorer',
    ['Клавиша меню'] = 'Menu key',
    ['Нажми новую клавишу. Esc оставит прежнюю'] = 'Press a new key. Esc keeps the old one',
    ['Открывает и закрывает меню. Команда /mods работает всегда'] = 'Opens and closes the menu. The /mods command always works',
    ['Нажми клавишу...'] = 'Press a key...',
    ['Все моды'] = 'All mods',
    ['. Их можно вернуть одной кнопкой'] = '. You can bring them back with one button',
    ['Выключает сразу всё. Потом те же моды можно вернуть одной кнопкой'] = 'Turns everything off at once. The same mods can be brought back with one button',
    ['Вернуть'] = 'Bring back',
    ['Выключить все'] = 'Turn all off',
    ['Моды на оружие только у меня'] = 'Weapon mods only for me',
    ['У остальных игроков стандартное оружие, игра нагружается меньше'] = 'Other players get the default weapons, so the game runs lighter',
    ['Включено'] = 'On',
    ['Выключено'] = 'Off',
    ['Режим для слабых ПК'] = 'Low-end PC mode',
    ['Отключает отображение моделей в меню, вместо них будут иконки'] = 'Turns off models in the menu and shows icons instead',
    ['Режим разработчика'] = 'Developer mode',
    ['Свои вкладки и перетаскивание модов между ними'] = 'Your own tabs, and dragging mods between them',
    ['Сброс настроек'] = 'Reset settings',
    ['Всё на этой странице станет как после установки'] = 'Everything on this page goes back to how it was after installation',
    ['Сбросить##reset'] = 'Reset##reset',
    ['Сбросить настройки?'] = 'Reset the settings?',
    ['Клавиша меню снова станет F9, режимы выключатся. Моды и любимое оружие не изменятся.'] = 'The menu key will be F9 again and the modes will be turned off. Mods and favorite weapons will not change.',
    ['Вернуть и стандартные вкладки'] = 'Restore the default tabs too',
    ['Автор: '] = 'Author: ',
    ['Windows не открыла браузер'] = 'Windows could not open the browser',
    ['Настройки'] = 'Settings',
    ['Моды'] = 'Mods',
    ['включено '] = 'enabled ',
    ['Закрыть'] = 'Close',
    ['Язык: русский. Нажми, чтобы включить английский'] = 'Language: English. Click to switch to Russian',
    ['Вернуться к модам'] = 'Back to mods',
    ['Обновить: заново просмотреть папку modloader'] = 'Refresh: scan the modloader folder again',
    ['Вернуть всё: настройки модов станут такими, какими были при загрузке скрипта'] = 'Undo all: mod settings go back to what they were when the script loaded',
    ['Сейчас ModLoader не загружает ни одного мода (IgnoreAllMods).'] = 'ModLoader is not loading any mods right now (IgnoreAllMods).',
    ['Разрешить загрузку##allow'] = 'Allow loading##allow',
    ['Моды снова загружаются'] = 'Mods are loading again',
    ['Всё возвращено как было'] = 'Everything is back as it was',
}

local File = {}

local function loadCfg()
    local f = io.open(CFG, 'r')
    if not f then return end
    for line in f:lines() do
        local k, v = line:match('^(%w+)%s*=%s*(%S+)')
        if k == 'fav' then cfg.fav[line:match('=%s*(.-)%s*$')] = true end  -- любимое оружие: имя папки мода, в нём бывают пробелы
        local n = tonumber(v)
        if k == 'key' then if n and n >= 1 and n <= 254 and n % 1 == 0 then cfg.key = n end
        elseif k == 'volume' then if n and n == n then cfg.volume = max(0, min(100, n)) end  -- n == n: tonumber понимает и «nan»
        elseif k == 'spin' then cfg.spin = v == 'true' elseif k == 'mine' then cfg.mine = v == 'true' elseif k == 'lite' then cfg.lite = v == 'true'
        elseif k == 'lang' then cfg.lang = v == 'en' and 'en' or 'ru'
        elseif k == 'dev' then cfg.dev = v == 'true' elseif k == 'sort' and (v == 'on' or v == 'new' or v == 'size') then cfg.sort = v end
    end
    f:close()
end

local function saveCfg()
    local t = { 'key = ' .. cfg.key, 'volume = ' .. cfg.volume, 'spin = ' .. tostring(cfg.spin), 'mine = ' .. tostring(cfg.mine), 'lite = ' .. tostring(cfg.lite),
                'sort = ' .. cfg.sort, 'dev = ' .. tostring(cfg.dev), 'lang = ' .. cfg.lang }
    for name in pairs(cfg.fav) do t[#t + 1] = 'fav = ' .. name end
    File.save(CFG, table.concat(t, '\r\n') .. '\r\n')
end

------------------------------------------------------------------------ чтение файлов мимо памяти Lua
for _, d in ipairs({
    'void* __stdcall mm_CreateFile(const char*, uint32_t, uint32_t, void*, uint32_t, uint32_t, void*) __asm__("CreateFileA");',
    'int __stdcall mm_ReadFile(void*, void*, uint32_t, uint32_t*, void*) __asm__("ReadFile");',
    'uint32_t __stdcall mm_SetFilePointer(void*, int32_t, int32_t*, uint32_t) __asm__("SetFilePointer");',
    'int __stdcall mm_CloseHandle(void*) __asm__("CloseHandle");',
    'void* __stdcall mm_VirtualAlloc(void*, size_t, uint32_t, uint32_t) __asm__("VirtualAlloc");',
    'int __stdcall mm_VirtualFree(void*, size_t, uint32_t) __asm__("VirtualFree");',
    'void* __stdcall mm_GetModule(const char*) __asm__("GetModuleHandleA");',
    'int __stdcall mm_VirtualProtect(void*, size_t, uint32_t, uint32_t*) __asm__("VirtualProtect");',
    'int __stdcall mm_MoveFile(const char*, const char*, uint32_t) __asm__("MoveFileExA");',
    'uint32_t __stdcall mm_GetAttr(const char*) __asm__("GetFileAttributesA");',
    'uint32_t __stdcall mm_SuspendThread(void*) __asm__("SuspendThread");',
    'uint32_t __stdcall mm_ResumeThread(void*) __asm__("ResumeThread");',
    'int __stdcall mm_GetThreadContext(void*, void*) __asm__("GetThreadContext");',
    'int __stdcall mm_SetEnv(const char*, const char*) __asm__("SetEnvironmentVariableA");',
    'void* __stdcall mm_CreateMapping(void*, void*, uint32_t, uint32_t, uint32_t, const char*) __asm__("CreateFileMappingA");',
    'int32_t __stdcall mm_QueryObject(void*, int, void*, uint32_t, uint32_t*) __asm__("NtQueryObject");',
    'void* __stdcall mm_CreateSemaphore(void*, int32_t, int32_t, const char*) __asm__("CreateSemaphoreA");',
    'int __stdcall mm_ReleaseSemaphore(void*, int32_t, int32_t*) __asm__("ReleaseSemaphore");',
    'uint32_t __stdcall mm_GetPid(void) __asm__("GetCurrentProcessId");',
    'uint32_t __stdcall mm_GetEnv(const char*, char*, uint32_t) __asm__("GetEnvironmentVariableA");',
    [[typedef struct __attribute__((packed)) { void* hwnd; uint32_t func; const char* from; const char* to; uint16_t flags;
        int32_t aborted; void* map; const char* title; } mm_fileop;]],
    'int __stdcall mm_FileOperation(mm_fileop*) __asm__("SHFileOperationA");',
    'uint32_t __stdcall mm_DriveType(const char*) __asm__("GetDriveTypeA");',
    'int __stdcall mm_VolumeRoot(const char*, char*, uint32_t) __asm__("GetVolumePathNameA");',
    'int __stdcall mm_VolumeName(const char*, char*, uint32_t) __asm__("GetVolumeNameForVolumeMountPointA");',
    'int32_t __stdcall mm_RegGet(void*, const char*, const char*, uint32_t, uint32_t*, void*, uint32_t*) __asm__("RegGetValueA");',
    'int __stdcall mm_PlaySound(const void*, void*, uint32_t) __asm__("PlaySoundA");',
    'intptr_t __stdcall mm_ShellRun(void*, const char*, const char*, const char*, const char*, int) __asm__("ShellExecuteA");',
    'typedef struct { int32_t Pitch; uint8_t* pBits; } mm_locked;',
    'typedef struct { float x, y, z; uint8_t b, g, r, a; float u, v; } mm_vertex;',
    'typedef struct { float m[16]; } mm_matrix;',
    'typedef struct { uint32_t X, Y, Width, Height; float MinZ, MaxZ; } mm_viewport;',
}) do pcall(ffi.cdef, d) end

local C, BAD = ffi.C, ffi.cast('void*', -1)
local U8P, U16P, U32P, I32P, F32P = ffi.typeof('uint8_t*'), ffi.typeof('uint16_t*'), ffi.typeof('uint32_t*'), ffi.typeof('int32_t*'), ffi.typeof('float*')

local function alloc(n)
    local p = C.mm_VirtualAlloc(nil, n + 4096, 0x3000, 4)  -- запас с нулями: заголовок на обрезанном конце файла не уведёт за границу
    if p == nil then error(L'не хватает памяти', 0) end
    return ffi.cast(U8P, p)
end
local function free(p) if p ~= nil then C.mm_VirtualFree(p, 0, 0x8000) end end

File.__index = File
local got = ffi.new('uint32_t[1]')
function File.open(src)  -- src = { path, base, size }
    local h = C.mm_CreateFile(src.path, 0x80000000, 7, nil, 3, 0x80, nil)
    if h == BAD then error(L'не открывается ' .. show(src.path:match('[^\\]+$')), 0) end
    return setmetatable({ h = h, base = src.base or 0, size = src.size }, File)
end
function File:read(off, n, dst)
    if off < 0 or n < 0 or off + n > self.size then return false end
    local at = self.base + off
    C.mm_SetFilePointer(self.h, ffi.cast('int32_t', ffi.cast('uint32_t', at)), ffi.new('int32_t[1]', floor(at / 4294967296)), 0)
    return C.mm_ReadFile(self.h, dst, n, got, nil) ~= 0 and got[0] == n
end
function File:close() if self.h then C.mm_CloseHandle(self.h); self.h = nil end end

function File.put(path, text)  -- nil: файл не открылся и остался как был; false: записан не до конца
    local f = io.open(path, 'wb')
    if not f then return nil end
    local done = f:write(text)
    return f:close() and done and true or false
end

-- Файл подменяется целиком: если игра упадёт посреди записи или кончится место, прежний останется нетронутым.
-- Для modloader.ini это важнее всего: по огрызку ModLoader включил бы все моды разом.
-- Временный файл лежит вне папки modloader, иначе ModLoader принял бы его за изменение.
function File.replace(from, to) return C.mm_MoveFile(from, to, 1 + 2 + 8) ~= 0 end
function File.save(path, text)
    lfs.mkdir(getWorkingDirectory() .. '\\config'); lfs.mkdir(CFGDIR)
    local name = path:match('[^\\]+$')
    local tmp = CFGDIR .. '\\' .. name .. '.tmp'
    local done = File.put(tmp, text)
    if done and File.replace(tmp, path) then return true end
    if done then  -- подменить не дали, например файл открыт в редакторе: пишем поверх, а временный бережём до конца записи
        done = File.put(path, text)
        if done == false then log(name .. ': ' .. u8:decode('записан не до конца, целый текст лежит в ') .. tmp); return false end
    end
    os.remove(tmp)
    if not done then log(name .. ': ' .. u8:decode('не записан, прежний файл цел')) end
    return done or false
end

local function u32(p, o) return ffi.cast(U32P, p + o)[0] end
local function u16(p, o) return ffi.cast(U16P, p + o)[0] end
local function cstr(p, n)
    local i = 0
    while i < n and p[i] ~= 0 do i = i + 1 end
    return ffi.string(p, i)
end

-- «Не число» и бесконечность в испорченном файле -> 0. LuaJIT берёт такие биты за своё служебное значение, например
-- за адрес строки, и падает, поэтому дробные числа из файлов сначала проходят здесь.
function File.clean(p, n)
    p = ffi.cast(U32P, p)
    for i = 0, n - 1 do if band(p[i], 0x7F800000) == 0x7F800000 then p[i] = 0 end end
end

------------------------------------------------------------------------ TXD: список текстур без загрузки картинок
local DXT = { [0x31545844] = 8, [0x33545844] = 16, [0x35545844] = 16 }

local function readTxd(src)
    local list, f, b = {}, File.open(src), ffi.new('uint8_t[128]')
    local ok, err = pcall(function()
        if not f:read(0, 12, b) or u32(b, 0) ~= 0x16 then error(L'это не TXD', 0) end
        local pos, seen = 12, 0
        while seen < 16384 and f:read(pos, 12, b) do  -- предел от испорченных файлов из миллионов пустых секций
            local id, size = u32(b, 0), u32(b, 4)
            seen = seen + 1
            if id == 0x15 and f:read(pos + 24, 88, b) then
                local plat = u32(b, 0)
                if plat == 8 or plat == 9 then
                    local t = {
                        path = src.path, base = src.base or 0, fsize = src.size, at = pos + 24 + 88,
                        name = cstr(b + 8, 32), raster = u32(b, 72), w = u16(b, 80), h = u16(b, 82),
                        depth = b[84], levels = max(1, b[85]),
                    }
                    if plat == 9 then
                        t.fmt = u32(b, 76)
                        t.alpha = band(b[87], 1) ~= 0
                    else
                        t.fmt = ({ [1] = 0x31545844, [2] = 0x33545844, [3] = 0x33545844, [4] = 0x35545844, [5] = 0x35545844 })[b[87]] or 0
                        t.alpha = u32(b, 76) ~= 0
                    end
                    t.fmt = ({ [0x32545844] = 0x33545844, [0x34545844] = 0x35545844 })[t.fmt] or t.fmt  -- DXT2/DXT4 лежат в файле так же, как DXT3/DXT5
                    t.block = DXT[t.fmt]
                    t.key = t.name:lower()
                    if t.w > 0 and t.h > 0 then list[#list + 1] = t end
                end
            elseif id ~= 1 and id ~= 3 and id ~= 0x15 then
                break
            end
            pos = pos + 12 + size
        end
    end)
    f:close()
    if not ok then error(err, 0) end
    return list
end

------------------------------------------------------------------------ DFF -> готовая сетка
local function rwver(v)
    if band(v, 0xFFFF0000) == 0 then return lshift(v, 8) end
    return band(rshift(v, 14), 0x3FF00) + 0x30000 + band(rshift(v, 16), 0x3F)
end

local function chunks(b, off, lim)  -- перебор вложенных секций RenderWare
    return function()
        if off + 12 > lim then return end
        local id, size, ver, at = u32(b, off), u32(b, off + 4), u32(b, off + 8), off + 12
        if at + size > lim then size = lim - at end
        off = at + size
        return id, at, size, ver
    end
end

local function readMaterial(b, at, size)
    local m = { r = 255, g = 255, b = 255, a = 255 }
    for id, p, n in chunks(b, at, at + size) do
        if id == 1 and n >= 16 then m.r, m.g, m.b, m.a = b[p + 4], b[p + 5], b[p + 6], b[p + 7]
        elseif id == 6 then
            for id2, p2, n2 in chunks(b, p, p + n) do
                if id2 == 2 then m.tex = cstr(b + p2, n2):lower(); break end
            end
        end
    end
    return m
end

local function readGeometry(b, at, size)
    local g = { mats = {} }
    for id, p, n, ver in chunks(b, at, at + size) do
        if id == 1 and not g.nv then
            local fmt = u32(b, p)
            g.nt, g.nv = u32(b, p + 4), u32(b, p + 8)
            if band(fmt, 0x01000000) ~= 0 then error(L'модель не для ПК', 0) end
            local q = p + 16 + (rwver(ver) < 0x34000 and 12 or 0)
            local sets = band(rshift(fmt, 16), 0xFF)
            if sets == 0 then sets = band(fmt, 0x80) ~= 0 and 2 or band(fmt, 4) ~= 0 and 1 or 0 end
            if band(fmt, 8) ~= 0 then q = q + 4 * g.nv end
            if sets > 0 then g.uv = q end
            q = q + sets * 8 * g.nv
            g.tris = q
            q = q + 8 * g.nt
            if g.nt > 2000000 or g.nv > 2000000 then error(L'модель слишком большая', 0) end
            if q + 24 > p + n then error(L'файл модели повреждён или защищён', 0) end
            local hasV, hasN = u32(b, q + 16) ~= 0, u32(b, q + 20) ~= 0
            q = q + 24
            if hasV then g.pos = q; q = q + 12 * g.nv end
            if hasN then g.nor = q; q = q + 12 * g.nv end
            if q > p + n then error(L'файл модели повреждён или защищён', 0) end
            File.clean(b + (g.uv or q), g.uv and g.nv * 2 or 0)
            File.clean(b + (g.pos or q), g.pos and g.nv * 3 or 0)
            File.clean(b + (g.nor or q), g.nor and g.nv * 3 or 0)
        elseif id == 8 then
            local refs, i = nil, 0
            for id2, p2, n2 in chunks(b, p, p + n) do
                if id2 == 1 and not refs then
                    refs = {}
                    for k = 1, min(u32(b, p2), floor(n2 / 4) - 1, 65536) do refs[k] = ffi.cast(I32P, b + p2)[k] end
                elseif id2 == 7 and refs then
                    i = i + 1
                    while refs[i] and refs[i] >= 0 do g.mats[i] = g.mats[refs[i] + 1]; i = i + 1 end
                    g.mats[i] = readMaterial(b, p2, n2)
                end
            end
            for k = i + 1, refs and #refs or 0 do if refs[k] >= 0 then g.mats[k] = g.mats[refs[k] + 1] end end
        elseif id == 3 then
            for id2, p2 in chunks(b, p, p + n) do if id2 == 0x50E then g.bin = p2; g.binEnd = p + n end end
        end
    end
    return g
end

-- Индексы треугольников по материалам: { [материал] = { n, int32[] } }
local function trianglesOf(b, g)
    local by = {}
    if g.nt > 0 then
        local t = ffi.cast(U16P, b + g.tris)  -- v2, v1, материал, v3
        for i = 0, g.nt - 1 do local m = t[i * 4 + 2]; by[m] = (by[m] or 0) + 3 end
        for m, n in pairs(by) do by[m] = { n = 0, idx = ffi.new('int32_t[?]', n) } end
        for i = 0, g.nt - 1 do
            local q = by[t[i * 4 + 2]]
            q.idx[q.n], q.idx[q.n + 1], q.idx[q.n + 2] = t[i * 4 + 1], t[i * 4], t[i * 4 + 3]
            q.n = q.n + 3
        end
    elseif g.bin then  -- у некоторых моделей список есть только в BinMesh
        local strip, count, p, all, nv = u32(b, g.bin) == 1, min(65536, u32(b, g.bin + 4)), g.bin + 12, 0, g.nv
        for _ = 1, count do
            if p + 8 > g.binEnd then break end
            local n, m = u32(b, p), u32(b, p + 4)
            p, all = p + 8, all + n
            if p + n * 4 > g.binEnd then break end
            if all > 6000000 then error(L'модель слишком большая', 0) end
            local s, q = ffi.cast(U32P, b + p), { n = 0, idx = ffi.new('int32_t[?]', max(3, n * 3)) }
            if strip then
                for i = 0, n - 3 do
                    local x, y, z = s[i], s[i + 1], s[i + 2]
                    if x ~= y and y ~= z and x ~= z and x < nv and y < nv and z < nv then
                        q.idx[q.n], q.idx[q.n + 1], q.idx[q.n + 2] = x, y, z
                        q.n = q.n + 3
                    end
                end
            else
                for i = 0, n - 1 do q.idx[i] = s[i] < nv and s[i] or nv end  -- nv: такой вершины нет, треугольник пропустим
                q.n = n - n % 3
            end
            by[m] = q
            p = p + n * 4
        end
    end
    return by
end

local function normalsOf(b, g)
    if g.nor then return ffi.cast(F32P, b + g.nor) end
    local N, P = ffi.new('float[?]', g.nv * 3), ffi.cast(F32P, b + g.pos)
    for _, q in pairs(g.by) do
        for i = 0, q.n - 1, 3 do
            local a, c, d = q.idx[i] * 3, q.idx[i + 1] * 3, q.idx[i + 2] * 3
            if a < g.nv * 3 and c < g.nv * 3 and d < g.nv * 3 then
                local ax, ay, az = P[c] - P[a], P[c + 1] - P[a + 1], P[c + 2] - P[a + 2]
                local bx, by, bz = P[d] - P[a], P[d + 1] - P[a + 1], P[d + 2] - P[a + 2]
                local x, y, z = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
                N[a], N[a + 1], N[a + 2] = N[a] + x, N[a + 1] + y, N[a + 2] + z
                N[c], N[c + 1], N[c + 2] = N[c] + x, N[c + 1] + y, N[c + 2] + z
                N[d], N[d + 1], N[d + 2] = N[d] + x, N[d + 1] + y, N[d + 2] + z
            end
        end
    end
    return N
end

local function mul(a, p)  -- поворот и сдвиг кадра a внутри родителя p
    local r = {}
    for i = 0, 3 do
        local x, y, z = a[i * 3 + 1], a[i * 3 + 2], a[i * 3 + 3]
        for j = 1, 3 do r[i * 3 + j] = x * p[j] + y * p[3 + j] + z * p[6 + j] + (i == 3 and p[9 + j] or 0) end
    end
    return r
end

local HIDE = { 'gunflash', 'muzzle', '_dam$', '_vlo$', '_lod$', '^shad' }
local PAINT = { ['60,255,0'] = { 150, 24, 28 }, ['255,0,175'] = { 205, 208, 214 } }  -- основной и второй цвет машин

local function parseDff(b, size, kind)
    local frames, names, geoms, atomics = {}, {}, {}, {}
    for id, at, n in chunks(b, 0, size) do
        if id == 0x10 then
            for id2, p, n2 in chunks(b, at, at + n) do
                if id2 == 0x0E then
                    local i = 0
                    for id3, q, n3 in chunks(b, p, p + n2) do
                        if id3 == 1 and #frames == 0 then
                            for k = 0, min(u32(b, q), floor((n3 - 4) / 56), 4096) - 1 do
                                local f, fr = ffi.cast(F32P, b + q + 4 + k * 56), {}
                                File.clean(f, 12)
                                for j = 0, 11 do fr[j + 1] = f[j] end
                                fr.parent = ffi.cast(I32P, b + q + 4 + k * 56 + 48)[0]
                                frames[k] = fr
                            end
                        elseif id3 == 3 then
                            for id4, r, n4 in chunks(b, q, q + n3) do if id4 == 0x253F2FE then names[i] = cstr(b + r, min(n4, 64)):lower() end end
                            i = i + 1
                            if i > 4096 then error(L'модель слишком большая', 0) end
                        end
                    end
                elseif id2 == 0x1A then
                    for id3, q, n3 in chunks(b, p, p + n2) do
                        if id3 == 0x0F then geoms[#geoms + 1] = readGeometry(b, q, n3) end
                    end
                elseif id2 == 0x14 then
                    for id3, q in chunks(b, p, p + n2) do
                        if id3 == 1 then atomics[#atomics + 1] = { u32(b, q), u32(b, q + 4) }; break end
                    end
                end
                if #geoms > 4096 or #atomics > 4096 then error(L'модель слишком большая', 0)
                end
            end
            break
        end
    end
    if #atomics == 0 then error(L'в файле нет модели', 0) end

    local world = {}
    local function ltm(i, depth)
        local f = frames[i]
        if not f then return { 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0 } end
        if not world[i] then
            world[i] = (f.parent >= 0 and depth < 200) and mul(f, ltm(f.parent, depth + 1)) or f
        end
        return world[i]
    end

    local draws = {}
    for _, a in ipairs(atomics) do
        local name, g, hide = names[a[1]] or '', geoms[a[2] + 1], false
        for _, h in ipairs(HIDE) do if name:find(h) then hide = true end end
        if g and g.pos and g.nv > 0 and not hide then
            draws[#draws + 1] = { g, ltm(a[1], 0) }
            local parent = frames[a[1]] and names[frames[a[1]].parent] or ''
            if kind == 'veh' and (name:find('^wheel') or parent:find('^wheel_.*dummy')) then
                -- в файле одно колесо, остальные игра ставит на свои места
                for i, nm in pairs(names) do
                    if nm:find('^wheel_.*dummy$') and nm ~= parent and nm ~= name then
                        local m = {}
                        for k, v in ipairs(ltm(i, 0)) do m[k] = v end
                        if nm:find('^wheel_l') then for k = 1, 6 do m[k] = -abs(m[k]) * (m[k] ~= 0 and 1 or 0) end end
                        draws[#draws + 1] = { g, m }
                    end
                end
                if #draws > 8192 then error(L'модель слишком большая', 0) end
            end
        end
    end
    if #draws == 0 then error(L'в модели нет видимых частей', 0) end

    local tv, ti = 0, 0
    for _, d in ipairs(draws) do
        local g = d[1]
        g.by = g.by or trianglesOf(b, g)
        for _, q in pairs(g.by) do tv, ti = tv + min(q.n, g.nv), ti + q.n end
        if tv * 24 + ti * 2 > 0x8000000 then error(L'модель слишком большая', 0) end  -- больше 128 МБ на одну модель
    end
    if ti == 0 then error(L'в модели нет треугольников', 0) end

    local mesh = { parts = {}, V = ffi.new('mm_vertex[?]', tv), I = ffi.new('uint16_t[?]', ti), nv = 0, ni = 0 }
    local V, I = mesh.V, mesh.I
    local x1, y1, z1, x2, y2, z2 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for _, d in ipairs(draws) do
        local g, m = d[1], d[2]
        g.N = g.N or normalsOf(b, g)
        local P, N, U = ffi.cast(F32P, b + g.pos), g.N, g.uv and ffi.cast(F32P, b + g.uv)
        local map = ffi.new('int32_t[?]', g.nv)
        for mi, q in pairs(g.by) do
            local mat = g.mats[mi + 1] or { r = 255, g = 255, b = 255, a = 255 }
            local paint = kind == 'veh' and PAINT[mat.r .. ',' .. mat.g .. ',' .. mat.b]
            local cr, cg, cb = mat.r, mat.g, mat.b
            if paint then cr, cg, cb = paint[1], paint[2], paint[3] end
            local base, start, cnt = mesh.nv, mesh.ni, 0
            ffi.fill(map, g.nv * 4, 0xFF)
            local ni = start
            for i = 0, q.n - 1, 3 do
                local i1, i2, i3 = q.idx[i], q.idx[i + 1], q.idx[i + 2]
                if i1 < g.nv and i2 < g.nv and i3 < g.nv and cnt < 65530 then
                    for k = 0, 2 do
                        local s = q.idx[i + k]
                        local to = map[s]
                        if to < 0 then
                            to = cnt
                            map[s], cnt = to, cnt + 1
                            local v, x, y, z = V[base + to], P[s * 3], P[s * 3 + 1], P[s * 3 + 2]
                            local wx = x * m[1] + y * m[4] + z * m[7] + m[10]
                            local wy = x * m[2] + y * m[5] + z * m[8] + m[11]
                            local wz = x * m[3] + y * m[6] + z * m[9] + m[12]
                            v.x, v.y, v.z = wx, wy, wz
                            x1, y1, z1 = min(x1, wx), min(y1, wy), min(z1, wz)
                            x2, y2, z2 = max(x2, wx), max(y2, wy), max(z2, wz)
                            x, y, z = N[s * 3], N[s * 3 + 1], N[s * 3 + 2]
                            local nx, ny, nz = x * m[1] + y * m[4] + z * m[7], x * m[2] + y * m[5] + z * m[8], x * m[3] + y * m[6] + z * m[9]
                            local l = sqrt(nx * nx + ny * ny + nz * nz)
                            if l > 1e-9 then nx, ny, nz = nx / l, ny / l, nz / l end
                            v.a = mat.a
                            v.r, v.g, v.b = nx * 127 + 128, ny * 127 + 128, nz * 127 + 128  -- пока нормаль, свет ниже
                            if U then v.u, v.v = U[s * 2], U[s * 2 + 1] else v.u, v.v = 0, 0 end
                        end
                        I[ni] = to
                        ni = ni + 1
                    end
                end
            end
            if ni > start then
                mesh.parts[#mesh.parts + 1] = { base = base, nv = cnt, start = start, nt = (ni - start) / 3, tex = mat.tex, glass = mat.a < 250,
                                                r = cr, g = cg, b = cb }
                mesh.nv, mesh.ni = base + cnt, ni
            end
        end
    end
    if mesh.ni == 0 then error(L'в модели нет треугольников', 0) end
    if kind == 'ped' and y2 - y1 > (z2 - z1) * 1.3 then  -- в файле скин лежит: рост по оси Y, лицо по Z
        for i = 0, mesh.nv - 1 do
            local v = V[i]
            v.y, v.z = -v.z, v.y
            v.g, v.b = 256 - max(1, v.b), v.g
        end
        y1, y2, z1, z2 = -z2, -z1, y1, y2
    end
    mesh.box = { x1, y1, z1, x2, y2, z2 }
    table.sort(mesh.parts, function(p, q)
        if p.glass ~= q.glass then return q.glass end
        return p.start < q.start
    end)

    -- свет считаем один раз: главный источник спереди-сверху и слабая подсветка сзади
    local lx, ly, lz = 0.45, -0.62, 0.64
    for _, p in ipairs(mesh.parts) do
        for i = p.base, p.base + p.nv - 1 do
            local v = V[i]
            local nx, ny, nz = (v.r - 128) / 127, (v.g - 128) / 127, (v.b - 128) / 127
            local d = nx * lx + ny * ly + nz * lz
            local s = 0.72 + (d > 0 and 0.34 * d or -0.10 * d) + 0.05 * nz
            if s > 1 then s = 1 end
            v.r, v.g, v.b = p.r * s, p.g * s, p.b * s
        end
    end
    return mesh
end

------------------------------------------------------------------------ Direct3D 9
local GPU = { live = {}, cells = {} }
local T, S = nil, nil  -- функции устройства и типы методов
do
    local function sig(ret, args) return ffi.typeof(ret .. '(__stdcall*)(void*' .. (args ~= '' and ', ' .. args or '') .. ')') end
    S = {
        Call = sig('long', ''), Release = sig('unsigned long', ''),
        CreateTexture = sig('long', 'unsigned, unsigned, unsigned, unsigned long, int, int, void**, void*'),
        CreateBuffer = sig('long', 'unsigned, unsigned long, unsigned long, int, void**, void*'),
        CreateDepth = sig('long', 'unsigned, unsigned, int, int, unsigned long, int, void**, void*'),
        SetRenderTarget = sig('long', 'unsigned long, void*'), GetRenderTarget = sig('long', 'unsigned long, void**'),
        Ptr = sig('long', 'void*'), GetPtr = sig('long', 'void**'),
        Clear = sig('long', 'unsigned long, const void*, unsigned long, unsigned long, float, unsigned long'),
        SetTransform = sig('long', 'int, const mm_matrix*'), SetViewport = sig('long', 'const mm_viewport*'),
        SetRenderState = sig('long', 'int, unsigned long'), CreateStateBlock = sig('long', 'int, void**'),
        SetTexture = sig('long', 'unsigned long, void*'), SetStage = sig('long', 'unsigned long, int, unsigned long'),
        DrawIndexed = sig('long', 'int, int, unsigned, unsigned, unsigned, unsigned'),
        SetFVF = sig('long', 'unsigned long'), SetStream = sig('long', 'unsigned, void*, unsigned, unsigned'),
        GetSurfaceLevel = sig('long', 'unsigned, void**'), Lock = sig('long', 'unsigned, unsigned, void**, unsigned long'),
        LockRect = sig('long', 'unsigned, mm_locked*, const void*, unsigned long'), UnlockRect = sig('long', 'unsigned'),
    }
end
local ppv, PPP = ffi.new('void*[1]'), ffi.typeof('void***')
local function method(o, i, s) return ffi.cast(S[s], ffi.cast(PPP, o)[0][i]) end

function GPU.init()
    if GPU.dev then return true end
    local p = getD3DDevicePtr()
    if not p or p == 0 then return false end
    GPU.dev, T = ffi.cast('void*', p), {}
    for name, q in pairs({ TestCooperativeLevel = { 3, 'Call' }, CreateTexture = { 23 }, CreateVB = { 26, 'CreateBuffer' }, CreateIB = { 27, 'CreateBuffer' },
        CreateDepth = { 29 }, SetRenderTarget = { 37 }, GetRenderTarget = { 38 }, SetDepth = { 39, 'Ptr' }, GetDepth = { 40, 'GetPtr' },
        BeginScene = { 41, 'Call' }, EndScene = { 42, 'Call' }, Clear = { 43 }, SetTransform = { 44 }, SetViewport = { 47 },
        SetRenderState = { 57 }, CreateStateBlock = { 59 }, SetTexture = { 65 }, SetTSS = { 67, 'SetStage' }, SetSampler = { 69, 'SetStage' },
        DrawIndexed = { 82 }, SetFVF = { 89 }, SetVS = { 92, 'Ptr' }, SetStream = { 100 }, SetIndices = { 104, 'Ptr' }, SetPS = { 107, 'Ptr' } }) do
        T[name] = method(GPU.dev, q[1], q[2] or name)
    end
    return true
end

-- Всё созданное держим в GPU.live: при потере устройства и выгрузке скрипта ничего не должно остаться
local function track(hr, what)
    if hr < 0 then error(what .. string.format(' %08X', hr % 4294967296), 0) end
    local o = ppv[0]
    GPU.live[tostring(o)] = o
    return o
end
local function release(o)
    if o == nil then return end
    local k = tostring(o)
    if GPU.live[k] then GPU.live[k] = nil; method(o, 2, 'Release')(o) end
end

function GPU.releaseAll()
    if T then pcall(function() T.SetTexture(GPU.dev, 0, nil); T.SetStream(GPU.dev, 0, nil, 0, 0); T.SetIndices(GPU.dev, nil) end) end
    local all = GPU.live
    GPU.live, GPU.sb, GPU.canvas, GPU.failed, GPU.cells = {}, nil, nil, nil, {}
    for _, o in pairs(all) do pcall(function() method(o, 2, 'Release')(o) end) end
end

local function make(create)  -- обычный пул, а где он запрещён (D3D9Ex) — динамический
    local hr = create(1, 0)
    if hr < 0 then hr = create(0, 0x200) end
    return hr
end

local locked = ffi.new('mm_locked')

-- Сжатая картинка прозрачна целиком? Так моды «удаляют» траву и мусор
local function blankBlocks(t, b, size)
    for o = 0, size - t.block, t.block do
        if t.block == 8 then  -- DXT1: прозрачная точка это код 3 при первом цвете не больше второго
            if not t.alpha or u16(b, o) > u16(b, o + 2) or u32(b, o + 4) ~= 0xFFFFFFFF then return false end
        elseif t.fmt == 0x33545844 then
            if u32(b, o) ~= 0 or u32(b, o + 4) ~= 0 then return false end
        else  -- DXT5: оба края прозрачные, либо все точки взяли код 0 или 6
            local a0, a1 = b[o], b[o + 1]
            local zero, six = true, a0 <= a1
            for i = 2, 7 do
                zero = zero and b[o + i] == 0
                six = six and b[o + i] == (i % 3 == 2 and 0xB6 or i % 3 == 0 and 0x6D or 0xDB)
            end
            if not (a0 == 0 and (a1 == 0 or zero) or six) then return false end
        end
    end
    return true
end

-- Картинка t из TXD -> текстура. limit — наибольшая нужная сторона.
function GPU.texture(t, limit)
    local dev, f = GPU.dev, File.open({ path = t.path, base = t.base, size = t.fsize })
    local buf, tex
    local ok, err = pcall(function()
        local pos, pal = t.at, nil
        local pf = band(t.raster, 0xF00)
        local pn = band(t.raster, 0x2000) ~= 0 and 256 or band(t.raster, 0x4000) ~= 0 and 16 or 0
        if pn > 0 then
            pal = ffi.new('uint8_t[?]', pn * 4)
            if not f:read(pos, pn * 4, pal) then error(L'палитра', 0) end
            pos = pos + pn * 4
        end
        -- уровни, которые действительно лежат в файле
        local levels, head, w, h = {}, ffi.new('uint8_t[4]'), t.w, t.h
        local bpp = (pal or t.depth == 4) and 8 or t.depth  -- с палитрой на точку всегда один байт
        for i = 1, t.levels do
            if not f:read(pos, 4, head) then break end
            local size = u32(head, 0)
            local need = t.block and max(1, floor((w + 3) / 4)) * max(1, floor((h + 3) / 4)) * t.block or w * h * bpp / 8
            if size < need or pos + 4 + need > f.size then break end
            levels[i] = { at = pos + 4, w = w, h = h, need = need, size = size }
            pos, w, h = pos + 4 + size, max(1, floor(w / 2)), max(1, floor(h / 2))
        end
        if #levels == 0 then error(L'картинка обрезана', 0) end
        local first = 1
        while levels[first + 1] and max(levels[first].w, levels[first].h) > limit do first = first + 1 end
        local big, step = levels[first], 1
        if not t.block then while max(big.w, big.h) / step > limit do step = step * 2 end end
        local count = step == 1 and #levels - first + 1 or 1
        local W, H = max(1, floor(big.w / step)), max(1, floor(big.h / step))
        tex = track(make(function(pool, usage) return T.CreateTexture(dev, W, H, count, usage, t.block and t.fmt or 21, pool, ppv, nil) end), 'CreateTexture')
        buf = alloc(big.need)
        for i = 0, count - 1 do
            local q = levels[first + i]
            if not f:read(q.at, q.need, buf) then error(L'картинка обрезана', 0) end
            local hr = method(tex, 19, 'LockRect')(tex, i, locked, nil, 0)
            if hr < 0 then error('LockRect', 0) end
            local bits, pitch = locked.pBits, locked.Pitch
            if i == 0 and t.block then t.blank = blankBlocks(t, buf, q.need) end
            if t.block then
                local row = max(1, floor((q.w + 3) / 4)) * t.block
                for y = 0, max(1, floor((q.h + 3) / 4)) - 1 do ffi.copy(bits + y * pitch, buf + y * row, row) end
            else
                local ow, oh = max(1, floor(q.w / step)), max(1, floor(q.h / step))
                for y = 0, oh - 1 do
                    local d, s = bits + y * pitch, buf + y * step * (q.w * bpp / 8)
                    if pal then
                        for x = 0, ow - 1 do
                            local c = s[x * step]
                            if pn == 16 then c = band(c, 15) end
                            d[x * 4], d[x * 4 + 1], d[x * 4 + 2] = pal[c * 4 + 2], pal[c * 4 + 1], pal[c * 4]
                            d[x * 4 + 3] = t.alpha and pal[c * 4 + 3] or 255
                        end
                    elseif bpp == 32 or bpp == 24 then
                        local by = bpp / 8
                        local solid = bpp == 24 or pf == 0x600 or not t.alpha
                        if by == 4 and step == 1 and not solid then ffi.copy(d, s, ow * 4)
                        else
                            for x = 0, ow - 1 do
                                local p = s + x * step * by
                                d[x * 4], d[x * 4 + 1], d[x * 4 + 2], d[x * 4 + 3] = p[0], p[1], p[2], solid and 255 or p[3]
                            end
                        end
                    elseif bpp == 16 then
                        local w16 = ffi.cast(U16P, s)
                        for x = 0, ow - 1 do
                            local c, r, g, b, a = w16[x * step], 0, 0, 0, 255
                            if pf == 0x200 then r, g, b = rshift(c, 11) * 255 / 31, band(rshift(c, 5), 63) * 255 / 63, band(c, 31) * 255 / 31
                            elseif pf == 0x300 then
                                r, g, b, a = band(rshift(c, 8), 15) * 17, band(rshift(c, 4), 15) * 17, band(c, 15) * 17, rshift(c, 12) * 17
                            else
                                r, g, b = band(rshift(c, 10), 31) * 255 / 31, band(rshift(c, 5), 31) * 255 / 31, band(c, 31) * 255 / 31
                                if pf == 0x100 then a = rshift(c, 15) * 255 end
                            end
                            d[x * 4], d[x * 4 + 1], d[x * 4 + 2], d[x * 4 + 3] = b, g, r, a
                        end
                    else
                        for x = 0, ow * 4 - 1 do d[x] = 255 end
                    end
                    if i == 0 and (y == 0 or t.blank) then
                        t.blank = true
                        for x = 0, ow - 1 do if d[x * 4 + 3] > 8 then t.blank = false; break end end
                    end
                end
            end
            method(tex, 20, 'UnlockRect')(tex, i)
        end
    end)
    f:close(); free(buf)
    if not ok then release(tex); error(err, 0) end
    return tex
end

function GPU.white()
    local t = track(make(function(pool, usage) return T.CreateTexture(GPU.dev, 4, 4, 1, usage, 21, pool, ppv, nil) end), 'CreateTexture')
    if method(t, 19, 'LockRect')(t, 0, locked, nil, 0) >= 0 then
        for y = 0, 3 do ffi.fill(locked.pBits + y * locked.Pitch, 16, 255) end
        method(t, 20, 'UnlockRect')(t, 0)
    end
    return t
end

function GPU.buffers(mesh)
    local vb, ib = mesh.nv * 24, mesh.ni * 2
    mesh.vb = track(make(function(pool, usage) return T.CreateVB(GPU.dev, vb, 8 + usage, 0x142, pool, ppv, nil) end), 'VertexBuffer')
    mesh.ib = track(make(function(pool, usage) return T.CreateIB(GPU.dev, ib, 8 + usage, 101, pool, ppv, nil) end), 'IndexBuffer')
    for _, q in ipairs({ { mesh.vb, mesh.V, vb }, { mesh.ib, mesh.I, ib } }) do
        if method(q[1], 11, 'Lock')(q[1], 0, 0, ppv, 0) < 0 then error('Lock', 0) end
        ffi.copy(ppv[0], q[2], q[3])
        method(q[1], 12, 'Call')(q[1])
    end
    mesh.V, mesh.I = nil, nil
end

-- Все модели рисуются на одном постоянном холсте: верхняя половина — большой вид, нижняя — картинки списка.
-- Если в кадре создать новую поверхность и рисовать на ней, ModernCore показывает этот кадр без чата и части худа.
local CW, CH, HALF = 2048, 4096, 2048
function GPU.prepare(bg)  -- один шаг за кадр; true — холст готов
    local c = GPU.canvas
    if c and c.ready then return true end
    if GPU.failed or not GPU.init() or T.TestCooperativeLevel(GPU.dev) ~= 0 then return false end
    local ok, err = pcall(function()
        if not c then
            c = {}
            c.tex = track(T.CreateTexture(GPU.dev, CW, CH, 1, 1, 21, 0, ppv, nil), 'RenderTarget')
            local hr = -1
            for _, fmt in ipairs({ 75, 77, 80 }) do  -- размер обязан совпадать с холстом: так требует DirectX 11 под ModernCore
                hr = T.CreateDepth(GPU.dev, CW, CH, fmt, 0, 0, 1, ppv, nil)
                if hr >= 0 then break end
            end
            c.depth = track(hr, 'DepthStencil')
            GPU.sb = track(T.CreateStateBlock(GPU.dev, 1, ppv), 'StateBlock')
            local q = { V = ffi.new('mm_vertex[4]'), I = ffi.new('uint16_t[6]', { 0, 1, 2, 2, 1, 3 }), nv = 4, ni = 6, parts = {}, box = { -1, -1, -1, 1, 1, 1 } }
            for i = 0, 3 do
                local v = q.V[i]
                v.x, v.y, v.z, v.u, v.v = band(i, 1) * 2 - 1, band(i, 2) - 1, 0.5, 0, 0
                v.a, v.r, v.g, v.b = 255, band(rshift(bg, 16), 255), band(rshift(bg, 8), 255), band(bg, 255)
            end
            GPU.buffers(q)
            q.white = GPU.white()
            c.back = q
            GPU.canvas = c
        elseif GPU.draw(c.back, { x = 0, y = 0, w = CW, h = CH }, 0, 0, 1) then c.ready = true end
    end)
    if not ok then GPU.failed = tostring(err); log(u8:decode(GPU.failed)) end
    return false
end

-- Место на холсте под картинку w x h; занятое давно не показанной картинкой освобождается
function GPU.cell(w, h, now_, keep)
    local cols = floor(CW / w)
    local best, age
    for i = 0, cols * floor((CH - HALF) / h) - 1 do
        local o = GPU.cells[i]
        if not o or o.w ~= w or o.h ~= h then best = i; break end
        if not keep[o] and (not age or o.used < age) then best, age = i, o.used end
    end
    if not best then return end
    local q = { cell = best, x = best % cols * w, y = HALF + floor(best / cols) * h, w = w, h = h, used = now_, full = true }
    for i, o in pairs(GPU.cells) do  -- размер мог смениться: убрать всё, что задето
        if o.x < q.x + w and q.x < o.x + o.w and o.y < q.y + h and q.y < o.y + o.h then o.gone = true; GPU.cells[i] = nil end
    end
    GPU.cells[best] = q
    return q
end
function GPU.uv(t) return imgui.ImVec2((t.x + 1) / CW, (t.y + 1) / CH), imgui.ImVec2((t.x + t.w - 1) / CW, (t.y + t.h - 1) / CH) end
local mat, idm, vp = ffi.new('mm_matrix'), ffi.new('mm_matrix'), ffi.new('mm_viewport')
idm.m[0], idm.m[5], idm.m[10], idm.m[15] = 1, 1, 1, 1

-- tight: вписать по точному силуэту (для картинок в списке), иначе с запасом на вращение
local function camera(mesh, w, h, yaw, pitch, zoom, tight)
    local b = mesh.box
    local cx, cy, cz = (b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2
    local hx, hy, hz = (b[4] - b[1]) / 2, (b[5] - b[2]) / 2, (b[6] - b[3]) / 2
    local sy, cyw, sp, cp = sin(yaw), cos(yaw), sin(pitch), cos(pitch)
    local fx, fy, fz = sy * cp, cyw * cp, -sp
    local rx, ry = cyw, -sy
    local ux, uy, uz = ry * fz, -rx * fz, rx * fy - ry * fx
    local sY = 1 / math.tan(0.26)
    local sX = sY * h / w
    local dist = 0
    if tight then
        for i = 0, 7 do
            local x, y, z = band(i, 1) > 0 and hx or -hx, band(i, 2) > 0 and hy or -hy, band(i, 4) > 0 and hz or -hz
            local X, Y, Z = x * rx + y * ry, x * ux + y * uy + z * uz, x * fx + y * fy + z * fz
            dist = max(dist, abs(X) * sX / 0.92 - Z, abs(Y) * sY / 0.92 - Z)
        end
    else
        local r = sqrt(hx * hx + hy * hy)
        dist = max(r * sX / 0.92, (hz * cp + r * abs(sp)) * sY / 0.90) + r * 0.45
    end
    dist = max(dist, 0.01) / zoom
    local R = sqrt(hx * hx + hy * hy + hz * hz)
    local near, far = max(dist - R * 1.05, dist * 0.02), dist + R * 1.1
    local A = far / (far - near)
    local m = mat.m
    m[0], m[1], m[2], m[3] = rx * sX, ux * sY, fx * A, fx
    m[4], m[5], m[6], m[7] = ry * sX, uy * sY, fy * A, fy
    m[8], m[9], m[10], m[11] = 0, uz * sY, fz * A, fz
    local dz = dist - (cx * fx + cy * fy + cz * fz)
    m[12], m[13], m[14], m[15] = -(cx * rx + cy * ry) * sX, -(cx * ux + cy * uy + cz * uz) * sY, dz * A - near * A, dz
end

local STATES = { { 23, 4 }, { 22, 1 }, { 8, 3 }, { 9, 2 }, { 137, 0 }, { 28, 0 }, { 52, 0 }, { 174, 0 }, { 168, 7 }, { 194, 0 }, { 152, 0 }, { 29, 0 },
                 { 26, 0 }, { 24, 0x50 }, { 25, 5 }, { 171, 1 }, { 206, 0 }, { 195, 0 }, { 175, 0 }, { 136, 1 }, { 7, 1 }, { 19, 5 }, { 20, 6 } }
local STAGES = { { 0, 1, 4 }, { 0, 2, 2 }, { 0, 3, 0 }, { 0, 4, 4 }, { 0, 5, 2 }, { 0, 6, 0 }, { 0, 11, 0 }, { 0, 24, 0 }, { 1, 1, 1 }, { 1, 4, 1 } }

local savedRT, savedDS = ffi.new('void*[1]'), ffi.new('void*[1]')
function GPU.draw(mesh, t, yaw, pitch, zoom, tight)  -- t — прямоугольник на холсте
    local dev, c = GPU.dev, GPU.canvas
    if not c or T.TestCooperativeLevel(dev) ~= 0 then return false end
    camera(mesh, t.w, t.h, yaw, pitch, zoom, tight)
    if method(c.tex, 18, 'GetSurfaceLevel')(c.tex, 0, ppv) < 0 then error('GetSurfaceLevel', 0) end
    local surf = ppv[0]
    GPU.draws = (GPU.draws or 0) + 1
    method(GPU.sb, 4, 'Call')(GPU.sb)
    savedRT[0], savedDS[0] = nil, nil
    T.GetRenderTarget(dev, 0, savedRT); T.GetDepth(dev, savedDS)
    local began = false
    local ok, err = pcall(function()  -- при любой ошибке игре возвращаются её поверхности и состояние
        if T.SetRenderTarget(dev, 0, surf) < 0 then error('SetRenderTarget', 0) end
        T.SetDepth(dev, c.depth)
        began = T.BeginScene(dev) >= 0
        vp.X, vp.Y, vp.Width, vp.Height, vp.MinZ, vp.MaxZ = t.x, t.y, t.w, t.h, 0, 1
        T.SetViewport(dev, vp)
        T.Clear(dev, 0, nil, 2, 0, 1, 0)  -- только глубина: рядом лежат другие картинки, фон рисуем сами
        T.SetVS(dev, nil); T.SetPS(dev, nil)
        T.SetFVF(dev, 0x142)
        for _, q in ipairs(STATES) do T.SetRenderState(dev, q[1], q[2]) end
        for _, q in ipairs(STAGES) do T.SetTSS(dev, q[1], q[2], q[3]) end
        for _, q in ipairs({ { 1, 1 }, { 2, 1 }, { 5, 2 }, { 6, 2 }, { 7, 2 }, { 11, 0 } }) do T.SetSampler(dev, 0, q[1], q[2]) end
        T.SetTransform(dev, 256, idm); T.SetTransform(dev, 2, idm); T.SetTransform(dev, 3, idm)
        T.SetStream(dev, 0, c.back.vb, 0, 24); T.SetIndices(dev, c.back.ib)
        T.SetRenderState(dev, 23, 8); T.SetRenderState(dev, 14, 0); T.SetRenderState(dev, 15, 0); T.SetRenderState(dev, 27, 0)
        T.SetRenderState(dev, 168, 15)  -- фон пишет и прозрачность, модель — только цвет
        T.SetTexture(dev, 0, c.back.white)
        T.DrawIndexed(dev, 4, 0, 0, 4, 0, 2)
        T.SetRenderState(dev, 23, 4); T.SetRenderState(dev, 168, 7)
        T.SetTransform(dev, 3, mat)
        T.SetStream(dev, 0, mesh.vb, 0, 24); T.SetIndices(dev, mesh.ib)
        local glass
        for _, p in ipairs(mesh.parts) do
            if p.glass ~= glass then
                glass = p.glass
                T.SetRenderState(dev, 14, glass and 0 or 1)
                T.SetRenderState(dev, 15, glass and 0 or 1)
                T.SetRenderState(dev, 27, glass and 1 or 0)
            end
            T.SetTexture(dev, 0, p.gpu or mesh.white)
            T.DrawIndexed(dev, 4, p.base, 0, p.nv, p.start, p.nt)
        end
    end)
    if began then T.EndScene(dev) end
    T.SetRenderTarget(dev, 0, savedRT[0]); T.SetDepth(dev, savedDS[0])
    for _, o in ipairs({ savedRT, savedDS }) do if o[0] ~= nil then method(o[0], 2, 'Release')(o[0]) end end
    method(surf, 2, 'Release')(surf)
    method(GPU.sb, 5, 'Call')(GPU.sb)
    if not ok then error(err, 0) end
    return true
end

------------------------------------------------------------------------ что есть в самой игре: IDE и IMG
local DB = { kind = {}, id = {}, txd = {}, sort = {}, img = nil }

function DB.ide(path)
    local f = io.open(path, 'rb')
    if not f then return end
    local text = f:read('*a')
    f:close()
    local sect
    for line in text:gmatch('[^\r\n]+') do
        line = line:gsub('#.*', ''):match('^%s*(.-)%s*$')
        if line:match('^%a[%w]*$') then sect = line:lower()
        elseif sect == 'peds' or sect == 'cars' or sect == 'weap' or sect == 'objs' or sect == 'tobj' or sect == 'anim' then
            local id, model, txd = line:match('^(%d+)%s*,%s*([^,%s]+)%s*,%s*([^,%s]+)')
            if id then
                model = model:lower()
                DB.kind[model] = ({ peds = 'ped', cars = 'veh', weap = 'weap' })[sect] or DB.kind[model] or 'obj'
                DB.id[model] = tonumber(id)
                DB.txd[model] = txd:lower()
                if sect == 'cars' then DB.sort[model] = (line:match('^[^,]+,[^,]+,[^,]+,%s*(%a+)') or ''):lower() end
            end
        end
    end
end

function DB.maps(dir)
    for name in lfs.dir(dir) do
        if name ~= '.' and name ~= '..' then
            local p = dir .. '\\' .. name
            if name:lower():match('%.ide$') then DB.ide(p) elseif lfs.attributes(p, 'mode') == 'directory' then DB.maps(p) end
        end
    end
end

function DB.load()
    if DB.ready then return end
    DB.ready = true
    if lfs.attributes(GAME .. '\\data\\maps', 'mode') then pcall(DB.maps, GAME .. '\\data\\maps') end
    for _, n in ipairs({ 'data\\default', 'data\\vehicles', 'data\\peds', 'SAMP\\SAMP', 'SAMP\\CUSTOM' }) do DB.ide(GAME .. '\\' .. n .. '.ide') end
end

function DB.find(file)  -- файл внутри gta3.img / gta_int.img
    if not DB.img then
        DB.img = {}
        for _, n in ipairs({ 'models\\gta_int.img', 'models\\gta3.img', 'SAMP\\SAMPCOL.img', 'SAMP\\CUSTOM.img', 'SAMP\\SAMP.img' }) do
            local path = GAME .. '\\' .. n
            local size = lfs.attributes(path, 'size')
            if size then
                pcall(function()
                    local f, head = File.open({ path = path, size = size }), ffi.new('uint8_t[8]')
                    if f:read(0, 8, head) and ffi.string(head, 4) == 'VER2' then
                        local cnt = u32(head, 4)
                        local b = alloc(cnt * 32)
                        if f:read(8, cnt * 32, b) then
                            for i = 0, cnt - 1 do
                                local e = b + i * 32
                                DB.img[cstr(e + 8, 24):lower()] = { path = path, base = u32(e, 0) * 2048, size = u16(e, 4) * 2048 }
                            end
                        end
                        free(b)
                    end
                    f:close()
                end)
            end
        end
    end
    return DB.img[file]
end

------------------------------------------------------------------------ modloader.ini
local INI = { text = nil }

function INI.split(text)
    local t = {}
    for line in (text:gsub('\r\n', '\n') .. '\n'):gmatch('(.-)\n') do t[#t + 1] = line end
    while #t > 0 and t[#t] == '' do table.remove(t) end
    return t
end
function INI.join() return table.concat(INI.lines, INI.eol) .. INI.eol end

function INI.load()
    local f = io.open(MLINI, 'rb')
    if not f then
        INI.error = L'Не найден modloader\\modloader.ini'
        if not INI.lines then INI.lines, INI.eol, INI.profile = {}, '\r\n', 'Default' end  -- без этого файла ModLoader загружает всё
        return false
    end
    local text = f:read('*a')
    f:close()
    INI.stamp = lfs.attributes(MLINI, 'modification')
    if text == INI.text then INI.error = INI.wrong; return false end
    INI.text = text
    INI.first = INI.first or text
    INI.eol = text:find('\r\n', 1, true) and '\r\n' or '\n'
    INI.lines = INI.split(text)
    INI.profile = INI.get('Folder.Config', 'Profile') or 'Default'
    INI.wrong = nil
    if not INI.section(INI.sect('Config')) and not INI.section(INI.sect('IgnoreMods')) and INI.profile:lower() ~= 'default' then
        INI.wrong = L'Профиль «' .. show(INI.profile) .. L'» лежит не в modloader.ini, такие профили меню не меняет'
    end
    INI.error = INI.wrong
    return true
end

-- Строка так, как её видит ModLoader: всё после «;» отброшено, а «#» для него обычный знак
function INI.code(line) return (line:gsub(';.*', ''):match('^%s*(.-)%s*$')) end

function INI.sect(kind) return 'Profiles.' .. INI.profile .. '.' .. kind end

function INI.section(name)  -- номера строк: заголовок и последняя строка секции
    local from
    name = '[' .. name:lower() .. ']'
    for i, line in ipairs(INI.lines) do
        local l = INI.code(line)
        if l:match('^%[.*%]$') then  -- «[txd] map» — это имя мода, а не заголовок
            if from then return from, i - 1 end
            if l:lower() == name then from = i end
        end
    end
    if from then return from, #INI.lines end
end

function INI.each(sect)  -- перебор: номер строки, ключ, значение
    local a, b = INI.section(sect)
    local i = a or 0
    return function()
        while a and i < b do
            i = i + 1
            local l = INI.code(INI.lines[i])
            if l ~= '' then
                local k, v = l:match('^(.-)%s*=%s*(.*)$')
                return i, (k or l), v
            end
        end
    end
end

function INI.get(sect, key)
    for _, k, v in INI.each(sect) do if k:lower() == key:lower() then return v end end
end

function INI.add(sect, line)
    local a, b = INI.section(sect)
    if not a then
        INI.lines[#INI.lines + 1] = ''
        INI.lines[#INI.lines + 1] = '[' .. sect .. ']'
        a, b = #INI.lines, #INI.lines
    end
    while b > a and INI.lines[b]:match('^%s*$') do b = b - 1 end
    table.insert(INI.lines, b + 1, line)
end

function INI.del(sect, key)
    local kill = {}
    for i, k in INI.each(sect) do if k:lower() == key:lower() then table.insert(kill, 1, i) end end
    for _, i in ipairs(kill) do table.remove(INI.lines, i) end
end

function INI.set(sect, key, value)
    for i, k in INI.each(sect) do
        if k:lower() == key:lower() then INI.lines[i] = k .. ' = ' .. value; return end
    end
    INI.add(sect, key .. ' = ' .. value)
end

local function glob(name, mask)  -- маски ModLoader: * и ?
    local p = mask:lower():gsub('[%^%$%(%)%%%.%[%]%+%-]', '%%%0'):gsub('%*', '.*'):gsub('%?', '.')
    return name:find('^' .. p .. '$') ~= nil
end

function INI.listed(kind, name)
    for _, k in INI.each(INI.sect(kind)) do if glob(name, k) then return k end end
end

local function yes(v) return v ~= nil and (v:lower() == 'true' or v == '1') end
function INI.state()
    INI.ignoreAll = yes(INI.get(INI.sect('Config'), 'IgnoreAllMods')) or yes(INI.get(INI.sect('Config'), 'IgnoreAllFiles'))
    INI.excludeAll = yes(INI.get(INI.sect('Config'), 'ExcludeAllMods'))
end

function INI.priority(name) return max(0, min(100, tonumber(INI.get(INI.sect('Priority'), name) or '') or 50)) end
function INI.enabled(name)
    if INI.excludeAll then return INI.listed('IncludeMods', name) ~= nil end
    return not INI.listed('IgnoreMods', name) and INI.priority(name) ~= 0
end

function INI.mask(name)  -- имя вида «[мод]» в файле выглядело бы заголовком секции, поэтому пишем его маской «?мод]»
    if name:match('^%[.*%]$') then name = '?' .. name:sub(2) end
    return (name:gsub('[;=]', '?'))  -- на этих знаках ModLoader обрывает имя
end

function INI.move(old, new)  -- папку переименовали: строки о ней остаются на своих местах, меняется только имя
    for _, kind in ipairs({ 'IgnoreMods', 'IncludeMods', 'ExclusiveMods', 'Priority' }) do
        local edits = {}
        for i, k, v in INI.each(INI.sect(kind)) do
            if k:lower() == old or k:lower() == INI.mask(old) then edits[i] = kind == 'Priority' and new .. ' = ' .. (v or '50') or INI.mask(new) end
        end
        for i, s in pairs(edits) do INI.lines[i] = s end
    end
end

-- Включить или выключить мод в списках. nil или текст, почему не вышло.
function INI.switch(name, on)
    local err = INI.edit(INI.mask(name), name, on)
    if err then INI.text = nil; INI.load() end  -- неудачная правка не должна попасть в файл со следующей
    return err
end

function INI.edit(line, name, on)
    if INI.excludeAll then
        if on then if not INI.listed('IncludeMods', name) then INI.add(INI.sect('IncludeMods'), line) end
        else INI.del(INI.sect('IncludeMods'), line) end
    elseif on then
        INI.del(INI.sect('IgnoreMods'), line)
        if INI.priority(name) == 0 then INI.del(INI.sect('Priority'), name) end
    elseif not INI.listed('IgnoreMods', name) then
        INI.add(INI.sect('IgnoreMods'), line)
    end
    if INI.enabled(name) ~= on then
        local mask = INI.listed(INI.excludeAll and 'IncludeMods' or 'IgnoreMods', name) or '?'
        return L'Мешает маска «' .. show(mask) .. L'» в modloader.ini'
    end
end

function INI.write(text) return File.save(MLINI, text) end

function INI.save()
    local text = INI.join()
    if text == INI.text then return true, true end
    if not INI.backup then  -- копия файла до первой правки за запуск
        INI.backup = File.save(CFGDIR .. '\\modloader.ini.bak', INI.text)
    end
    if not INI.write(text) then return false end
    INI.text, INI.stamp = text, lfs.attributes(MLINI, 'modification')
    return true
end

------------------------------------------------------------------------ список модов
local WEAPON = {
    colt45 = '9mm', silenced = '9mm с глушителем', desert_eagle = 'Desert Eagle', chromegun = 'Shotgun', sawnoff = 'Sawn-off', shotgspa = 'Combat Shotgun',
    micro_uzi = 'Micro Uzi', mp5lng = 'MP5', tec9 = 'Tec-9', ak47 = 'AK-47', m4 = 'M4', cuntgun = 'Country Rifle', sniper = 'Sniper Rifle',
    rocketla = 'RPG', heatseek = 'HS Rocket', flame = 'Огнемёт', minigun = 'Minigun', grenade = 'Граната', teargas = 'Слезоточивый газ', molotov = 'Молотов',
    satchel = 'Взрывчатка', bomb = 'Детонатор', spraycan = 'Баллончик', fire_ex = 'Огнетушитель', camera = 'Фотоаппарат', gun_para = 'Парашют',
    brassknuckle = 'Кастет', golfclub = 'Клюшка', nitestick = 'Дубинка', knifecur = 'Нож', bat = 'Бита', shovel = 'Лопата', poolcue = 'Кий',
    katana = 'Катана', chnsaw = 'Бензопила', gun_cane = 'Трость', flowera = 'Цветы',
}
local CATS = { { 'all', 'Все' }, { 'weap', 'Оружие' }, { 'ped', 'Скины' }, { 'veh', 'Транспорт' }, { 'fx', 'Эффекты' }, { 'ui', 'Интерфейс' },
               { 'obj', 'Мир' }, { 'snd', 'Звуки' }, { 'other', 'Прочее' } }
local CATNAME = {}
for _, c in ipairs(CATS) do CATNAME[c[1]] = c[2]; c.ru = c[2] end

local Mods = { list = {}, byName = {}, cats = {}, odd = {}, offFile = CFGDIR .. '\\off.ini' }

-- Вкладки. m.cat — что это за мод на самом деле, m.tab — в какой вкладке он лежит: в режиме разработчика их меняют
local Tabs = { file = CFGDIR .. '\\tabs.ini', list = {}, put = {}, gone = {} }

function Tabs.find(id) for i, c in ipairs(Tabs.list) do if c[1] == id then return i, c end end end

function Tabs.fill()  -- стандартные вкладки, которых нет в списке и которые не удаляли
    for i, c in ipairs(CATS) do
        if not Tabs.find(c[1]) and not Tabs.gone[c[1]] then table.insert(Tabs.list, min(i, #Tabs.list + 1), { c[1], c[2] }) end
    end
end

function Tabs.load()
    Tabs.list, Tabs.put, Tabs.gone = {}, {}, {}
    local f = io.open(Tabs.file, 'r')
    if f then
        for line in f:lines() do
            local k, id, v = line:match('^(%w+)%s*=%s*(%w+)%s*|?%s*(.-)%s*$')
            if k == 'tab' and v ~= '' and not Tabs.find(id) then Tabs.list[#Tabs.list + 1] = { id, v }
            elseif k == 'gone' and CATNAME[id] and id ~= 'all' and id ~= 'other' then Tabs.gone[id] = true
            elseif k == 'put' and v ~= '' then Tabs.put[v] = id end
        end
        f:close()
    end
    Tabs.fill()
    Tabs.names()
end

function Tabs.names()  -- стандартные названия — на языке меню, свои не трогаем
    for _, q in ipairs(CATS) do
        local _, c = Tabs.find(q[1])
        if c and (c[2] == q.ru or c[2] == L.en[q.ru]) then c[2] = L(q.ru) end
    end
end

function Tabs.save()
    local t = {}
    for _, c in ipairs(Tabs.list) do t[#t + 1] = 'tab = ' .. c[1] .. ' | ' .. c[2] end
    for id in pairs(Tabs.gone) do t[#t + 1] = 'gone = ' .. id end
    for name, id in pairs(Tabs.put) do t[#t + 1] = 'put = ' .. id .. ' | ' .. name end
    File.save(Tabs.file, table.concat(t, '\r\n') .. '\r\n')
end

function Tabs.home(m) return Tabs.find(m.cat) and m.cat or 'other' end  -- куда мод попадает сам

function Tabs.count()
    Mods.cats = { all = #Mods.list }
    for _, m in ipairs(Mods.list) do
        local id = Tabs.put[m.name]
        m.tab = id and id ~= 'all' and Tabs.find(id) and id or Tabs.home(m)
        Mods.cats[m.tab] = (Mods.cats[m.tab] or 0) + 1
    end
end

function Tabs.changed() Tabs.save(); Tabs.count() end

function Tabs.clean(s) return (s:gsub('[%c#]', ''):match('^%s*(.-)%s*$')) end

function Tabs.taken(name, but) for _, c in ipairs(Tabs.list) do if c[2] == name and c[1] ~= but then return true end end end

function Tabs.add(name)
    local n = 1
    while Tabs.find('my' .. n) do n = n + 1 end
    local at = #Tabs.list
    if at == 0 or Tabs.list[at][1] ~= 'other' then at = at + 1 end  -- «Прочее» остаётся последним
    table.insert(Tabs.list, at, { 'my' .. n, name })
    Tabs.changed()
    return 'my' .. n
end

function Tabs.remove(id)
    local i = Tabs.find(id)
    if not i or id == 'all' or id == 'other' then return end
    table.remove(Tabs.list, i)
    if CATNAME[id] then Tabs.gone[id] = true end
    for name, to in pairs(Tabs.put) do if to == id then Tabs.put[name] = nil end end
    Tabs.changed()
end

function Tabs.move(m, id)
    if id == Tabs.home(m) then Tabs.put[m.name] = nil else Tabs.put[m.name] = id end
    Tabs.changed()
end

function Tabs.place(id, to)  -- вкладку id поставить на место вкладки to
    local i, c = Tabs.find(id)
    local j = Tabs.find(to)
    if not i or not j then return end
    table.remove(Tabs.list, i)
    table.insert(Tabs.list, max(2, j), c)
    Tabs.changed()
end

function Mods.arrange()  -- порядок карточек. При включении мода не вызывается, чтобы карточки не прыгали под мышкой
    local by = cfg.sort
    table.sort(Mods.list, function(a, b)
        if by == 'on' and a.on ~= b.on then return a.on == true end
        if by == 'size' and a.size ~= b.size then return a.size > b.size end
        if by == 'new' and a.born ~= b.born then return a.born > b.born end
        return a.name < b.name
    end)
end

-- «Выключить все моды»: какие были включены, помнит отдельный файл, поэтому вернуть их можно и после перезапуска
function Mods.keepOff(names)
    Mods.off = names
    if not names then os.remove(Mods.offFile); return end
    local t = {}
    for name in pairs(names) do t[#t + 1] = name end
    File.save(Mods.offFile, table.concat(t, '\r\n') .. '\r\n')
end

function Mods.loadOff()
    local f = io.open(Mods.offFile, 'r')
    if not f then return end
    Mods.off = {}
    for line in f:lines() do if line ~= '' then Mods.off[line] = true end end
    f:close()
end

function Mods.parked()  -- сколько модов ждут возвращения
    local n = 0
    for name in pairs(Mods.off or {}) do
        local m = Mods.byName[name]
        if m and not m.on then n = n + 1 end
    end
    return n
end
local PLUGIN = { dff = 1, txd = 1, ifp = 1, dat = 1, ide = 1, ipl = 1, col = 1, fxp = 1, fxt = 1, cfg = 1, asi = 1, cs = 1, wav = 1, scm = 1, gxt = 1, img = 1, dll = 1 }
local CODE = { asi = 1, dll = 1, cleo = 1, cs = 2, cs3 = 2, cs4 = 2, cs5 = 2, cm = 2 }  -- программы: 1 библиотеки, 2 скрипты CLEO
local PICTURE = { png = 1, jpg = 1, jpeg = 1, bmp = 1, webp = 1 }

-- Фист и прицел обычной картинкой, без hud.txd. По имени файла узнаём сами, остальное выбирают кнопками в меню;
-- выбор лежит в папке мода, в файле ModMenu.pic, поэтому переживает переименование и копирование папки.
local Pic = { note = 'ModMenu.pic', cache = {}, state = nil }
Pic.roles = {
    { id = 'fist', key = '*fist', tex = 'fist', title = 'Фист', at = 0xBAB1FC, max = 512 },
    { id = 'site', key = '*site', tex = 'siteM16', title = 'Прицел', at = 0xBAB200, max = 256 },
}
Pic.names = { fist = 'fist', ['фист'] = 'fist', sitem16 = 'site', ['прицел'] = 'site', crosshair = 'site' }

function Pic.read(m)  -- какие картинки мода чем служат: m.role = { fist = файл, site = файл }
    m.role, m.picks, m.fav = {}, {}, {}
    for _, f in ipairs(m.files) do
        if f.name:lower() == Pic.note:lower() then
            local h = io.open(f.path, 'rb')
            for line in (h and h:read('*a') or ''):gmatch('[^\r\n]+') do
                local id, v = line:match('^(%w+)%s*=%s*(.-)%s*$')
                if id == 'fav' then m.fav[v] = true elseif id then m.picks[id] = v end
            end
            if h then h:close() end
        end
    end
    local cut = #MLDIR + #m.folder + 3
    for _, f in ipairs(m.files) do
        if PICTURE[f.ext] and not f.off then
            f.rel = f.path:sub(cut)
            -- string.lower не знает русских букв, поэтому пробуем имя и с маленькой, и с большой
            local id = Pic.names[f.base] or Pic.names[u8(f.base)] or ({ ['Фист'] = 'fist', ['Прицел'] = 'site' })[u8(f.base)]
            -- в bmp нет прозрачности, поэтому рядом с ним png важнее
            if id and not m.picks[id] and (not m.role[id] or f.ext == 'png' and m.role[id].ext ~= 'png') then m.role[id] = f end
            for _, r in ipairs(Pic.roles) do if m.picks[r.id] == f.rel then m.role[r.id] = f end end
        end
    end
end

function Pic.sub(m)
    local t = {}
    for _, r in ipairs(Pic.roles) do if m.role[r.id] then t[#t + 1] = #t == 0 and r.title or r.id == 'site' and L'прицел' or r.title end end
    return #t > 0 and table.concat(t, L' и ') or nil
end

function Pic.gallery(m)  -- мод нужен ради картинок (фисты, прицелы), даже если рядом лежит чужой txd
    for _, it in ipairs(m.items) do if it.model then return false end end
    return #m.pics > 0 and (#m.pics >= 10 or m.role.fist ~= nil or m.role.site ~= nil)
end

local function walk(dir, out, depth, linked)
    for name in lfs.dir(dir) do
        if name ~= '.' and name ~= '..' then
            local p = dir .. '\\' .. name
            local a = lfs.attributes(p)
            if a and a.mode == 'directory' then
                -- папка-ссылка может вести на саму себя, поэтому внутри ссылки по другим ссылкам не ходим
                local link = band(C.mm_GetAttr(p), 0x400) ~= 0
                if depth < 12 and name:sub(1, 1) ~= '.' and not (link and linked) then walk(p, out, depth + 1, linked or link) end
            elseif a then
                -- «модель.dff.off»: файл, который не выбрали в этом меню
                local off = name:lower():find('%.dff%.off$') or name:lower():find('%.txd%.off$')
                if off then name = name:sub(1, -5) end
                local base, ext = name:match('^(.*)%.([^%.]+)$')
                out[#out + 1] = { path = p, size = a.size, name = name, base = (base or name):lower(), ext = (ext or ''):lower(), off = off and true or nil }
            end
        end
    end
end

local function itemTitle(it)
    local id = it.id and (it.kind == 'ped' or it.kind == 'veh') and it.id .. '  ' or ''
    return id .. (it.kind == 'weap' and WEAPON[it.name] or show(it.name))
end

local function inspect(m)  -- что внутри мода и что из этого можно показать
    m.items, m.pics, m.sounds, m.guns, m.set, m.count, m.size = {}, {}, {}, {}, {}, 0, 0
    local dffs, txds, score, map = {}, {}, {}, false
    for _, f in ipairs(m.files) do
        m.size = m.size + f.size
        map = map or f.ext == 'ide' or f.ext == 'ipl'
        if f.off then  -- не выбран: для ModLoader этого файла нет
        elseif PLUGIN[f.ext] then
            m.set[f.base .. '.' .. f.ext] = f
            m.count = m.count + 1
        elseif PICTURE[f.ext] then m.pics[#m.pics + 1] = f end
        if CODE[f.ext] then m.code = f.ext; m.cleo = m.cleo or CODE[f.ext] == 2 end
        local same = f.ext == 'dff' and dffs or f.ext == 'txd' and txds
        if same and not (f.off and same[f.base]) then same[f.base] = f end
        if f.ext == 'wav' then
            f.label = show((f.path:sub(#MLDIR + #m.folder + 3, -5):gsub('\\', ' / ')))
            m.sounds[#m.sounds + 1] = f
            score.snd = 0.1  -- если есть хоть одна модель, мод попадёт в её раздел
        end
        if f.ext == 'fxp' or f.base == 'effectspc' or f.base == 'particle' then score.fx = (score.fx or 0) + 1
        elseif f.ext == 'txd' and (f.base:find('^radar%d') or f.base:find('^fronten') or f.base:find('^fonts') or f.base == 'hud' or f.base:find('^loads')) then
            score.ui = (score.ui or 0) + 1
        end
    end
    Pic.read(m)
    for _, r in ipairs(Pic.roles) do
        if m.role[r.id] then m.set[r.key] = m.role[r.id]; m.count = m.count + 1; score.ui = (score.ui or 0) + 1 end
    end
    local used, peds = {}, 0
    for _, set in ipairs({ dffs, txds }) do for base in pairs(set) do if DB.kind[base] == 'ped' then peds = peds + 1 end end end
    local guess = peds > 5 and 'ped' or 'obj'  -- в сборке скинов незнакомые имена — тоже скины
    for base, f in pairs(dffs) do
        local kind = DB.kind[base] or guess
        local txd = txds[base] and base or DB.txd[base] or base
        used[txd] = true
        m.items[#m.items + 1] = { name = base, kind = kind, dff = f, txd = txds[txd], txdName = txd, id = DB.id[base], model = true }
        score[kind] = (score[kind] or 0) + 1
    end
    for base, f in pairs(txds) do
        if not used[base] then
            local kind = DB.kind[base] or guess == 'ped' and DB.find(base .. '.dff') and 'ped' or nil
            local model = kind == 'ped' or kind == 'weap' or kind == 'veh'
            m.items[#m.items + 1] = { name = base, kind = model and kind or 'txd', txd = f, txdName = base, id = model and DB.id[base] or nil, model = model }
            if model then score[kind] = (score[kind] or 0) + 1
            elseif not (score.ui or score.fx) then score.obj = (score.obj or 0) + 0.5 end
        end
    end
    local ORDER = { weap = 1, ped = 2, veh = 3, obj = 4, txd = 5 }
    table.sort(m.items, function(a, b)
        if a.kind ~= b.kind then return ORDER[a.kind] < ORDER[b.kind] end
        local p, q = a.id or 1e9, b.id or 1e9
        if p ~= q then return p < q end
        return a.name < b.name
    end)
    table.sort(m.pics, function(a, b) return a.path < b.path end)
    table.sort(m.sounds, function(a, b) return a.path < b.path end)
    m.using, m.pick = 0, #m.items > 1 and not map  -- в моде карты модели связаны между собой, по одной их не включить
    for _, it in ipairs(m.items) do
        it.on = not (it.dff or it.txd).off
        if it.on then m.using = m.using + 1 end
        if it.kind == 'weap' then m.guns[it.name] = true end
    end
    -- папка с одними картинками — это фисты и прицелы, даже если сейчас ни одна не выбрана
    if not next(score) and #m.pics > 0 and (next(m.picks) or m.count == 0 and not m.code) then score.ui = 0.1 end
    m.cat = 'other'
    local best = 0
    for _, c in ipairs({ 'weap', 'ped', 'veh', 'fx', 'ui', 'obj', 'snd' }) do if (score[c] or 0) > best then best, m.cat = score[c], c end end
    if #m.items == 1 and m.items[1].kind ~= 'txd' then m.sub = itemTitle(m.items[1])
    elseif #m.items > 1 then m.sub = CATNAME[m.cat] .. ': ' .. (m.using < #m.items and m.using .. L' из ' or '') .. #m.items
    elseif m.cat == 'snd' then m.sub = L'Звуки: ' .. #m.sounds
    elseif Pic.sub(m) then m.sub = Pic.sub(m)
    elseif m.count == 0 and #m.pics > 0 then m.sub = L'Картинки: ' .. #m.pics
    else m.sub = m.count .. L' файл(ов)' end
end

-- Кто победит в споре за один файл: больше приоритет, при равном — дальше по алфавиту
local function stronger(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.name > b.name
end

function Mods.refresh()  -- пересчитать состояние по modloader.ini, диск не трогаем
    Tabs.count()
    if not INI.lines then return end
    Mods.rev = (Mods.rev or 0) + 1
    INI.state()
    Mods.on = 0
    for _, m in ipairs(Mods.list) do
        m.on, m.priority = INI.enabled(m.name), INI.priority(m.name)
        if m.on then Mods.on = Mods.on + 1 end
    end
    if Mods.off and #Mods.list > 0 and not INI.error and Mods.parked() == 0 then Mods.keepOff(nil) end  -- всё уже вернули другим способом
    for _, m in ipairs(Mods.list) do
        m.lost, m.by = 0, nil
        for f in pairs(m.set) do  -- by: чей файл игра берёт вместо файла этого мода (у выключенного — кто стоит на его месте)
            local best
            for _, o in ipairs(Mods.list) do
                if o ~= m and o.on and o.set[f] and (not m.on or stronger(o, m)) and (not best or stronger(o, best)) then best = o end
            end
            if best then
                if m.on then m.lost = m.lost + 1 end
                if not m.by or stronger(best, m.by) then m.by = best end
            end
        end
    end
end

local function dropThumb(m)
    if m.thumb and m.thumb.cell then
        if GPU.cells[m.thumb.cell] == m.thumb then GPU.cells[m.thumb.cell] = nil end
    elseif m.thumb then release(m.thumb.tex) end
    if m.icon then release(m.icon.tex) end
end

function Mods.scan()
    Mods.seen = true
    DB.load()
    local old = Mods.byName
    Mods.list, Mods.byName = {}, {}
    if lfs.attributes(MLDIR, 'mode') ~= 'directory' then INI.error = L'Папка modloader не найдена'; return end
    for name in lfs.dir(MLDIR) do
        local mode = lfs.attributes(MLDIR .. '\\' .. name, 'mode')
        if mode == nil or mode == 'directory' and Mods.byName[name:lower()] then  -- буквы не из кодировки Windows: вместо них приходят «?» или похожие
            if not Mods.odd[name] then Mods.odd[name] = true; log(u8:decode('папка пропущена, в имени есть буквы не из русского и английского: ') .. name) end
        elseif name:sub(1, 1) ~= '.' and mode == 'directory' then
            local m = { title = show(name), name = name:lower(), folder = name, files = {} }
            walk(MLDIR .. '\\' .. name, m.files, 0)
            inspect(m)
            m.born = lfs.attributes(MLDIR .. '\\' .. name, 'change') or 0  -- в Windows это время появления папки
            local sig = {}
            for _, f in ipairs(m.files) do if f.name ~= Pic.note then sig[#sig + 1] = f.name .. f.size end end
            table.sort(sig)
            m.sig = table.concat(sig, '|')
            local o = old[m.name]
            if o and o.sig == m.sig then m.thumb, m.icon, m.restart = o.thumb, o.icon, o.restart
            elseif o then dropThumb(o) end
            Mods.list[#Mods.list + 1] = m
            Mods.byName[m.name] = m
        end
    end
    for n, o in pairs(old) do if not Mods.byName[n] then dropThumb(o) end end
    Mods.refresh()
    Mods.arrange()
end

-- ModLoader не проверяет файлы: пустую или недокачанную модель он отдаст игре, и та зависнет или упадёт.
-- Первый ответ: почему включать нельзя. Второй: файл подозрительный, но бывает и рабочим (защищённые модели).
function Mods.broken(m)
    local soft
    for _, f in ipairs(m.files) do
        -- длину пути от папки игры ModLoader хранит в одном байте, а Windows обрывает полный путь на 259 знаках:
        -- такой файл он прочитал бы по обрезанному имени
        local long = max(#f.path - #GAME - 1 - 255, #f.path - 259)
        if long > 0 then return L'слишком длинный путь к ' .. show(f.name) .. L', сократи имена папок на ' .. long .. L' зн.' end
        if (f.ext == 'dff' or f.ext == 'txd') and not f.off then
            local h = io.open(f.path, 'rb')
            if not h then return L'не открывается ' .. show(f.name) end
            local s = h:read(12) or ''
            h:close()
            if #s < 12 or s:sub(1, 4) == '\0\0\0\0' or (f.ext == 'txd' and s:sub(1, 4) ~= '\22\0\0\0') then
                return L'файл ' .. show(f.name) .. L' пустой или повреждён'
            end
            if f.size > 0xFFFF * 2048 then return L'файл ' .. show(f.name) .. L' больше 128 МБ, игра столько не прочитает' end
            local a, b, c, d = s:byte(5, 8)
            if 12 + a + b * 256 + c * 65536 + d * 16777216 > f.size then soft = soft or show(f.name) end
        end
    end
    return nil, soft
end

------------------------------------------------------------------------ применение: пишем ini и следим за ответом ModLoader
local Apply = { text = nil, at = 0 }

function Apply.say(text, bad) Apply.text, Apply.bad, Apply.at = text, bad, now() end

local function logSize() return Apply.logPos() or lfs.attributes(MLLOG, 'size') or 0 end

function Apply.config()
    local f, c = io.open(MLDIR .. '\\.data\\config.ini', 'r'), {}
    if f then
        for line in f:lines() do
            local k, v = line:match('^%s*(%w+)%s*=%s*(%S+)')
            if k then c[k:lower()] = v end
        end
        f:close()
    end
    Apply.auto = not c.autorefresh or yes(c.autorefresh)
    Apply.canLog = (not c.enablelog or yes(c.enablelog)) and (not c.immediateflushlog or yes(c.immediateflushlog))
end

-- ModLoader выжидает 1000 мс после каждой записи в свою папку (refresh_delay в watcher.cpp).
-- Пауза нужна при копировании модов, поэтому убираем её только на время своей правки ini.
-- Адрес верен лишь для этой сборки modloader.asi; с другой всё работает, но с обычной паузой.
function Apply.delay(ms)
    if Apply.pause == nil then
        Apply.pause = false
        local base = Apply.loader()
        if base then
            local p = ffi.cast('int32_t*', base + 0x992B0)  -- 64-битное число, старшая половина ноль
            if (p[0] == 1000 or p[0] == 30) and p[1] == 0 then Apply.pause = p end
        end
    end
    if Apply.pause then Apply.pause[0] = ms end
end

function Apply.loader()  -- начало modloader.asi в памяти, только для сборки 0.3.7
    local base = ffi.cast('uint8_t*', C.mm_GetModule('modloader.asi'))
    if base == nil then return end
    local pe = base + ffi.cast('int32_t*', base + 0x3C)[0]
    if u32(pe, 8) == 0x5A5E2BE0 and u32(pe, 0x50) == 0xB2000 then return base end
end

-- Два окна игры пишут в один modloader.log, каждое со своего места, поэтому размер файла ничего не говорит.
-- Берём место, до которого дописал ModLoader именно этого окна: его FILE* -> номер файла -> файл Windows.
function Apply.logPos()
    local base = Apply.loader()
    if not base then return end
    local f = ffi.cast('uint8_t**', base + 0xA72CC)[0]
    if f == nil then return end
    local n = ffi.cast(I32P, f + 0x10)[0]
    if n < 0 or n > 8191 then return end
    local list = ffi.cast('uint8_t**', base + 0xA7E50)[rshift(n, 6)]
    if list == nil then return end
    local h = ffi.cast('void**', list + band(n, 63) * 0x30 + 0x18)[0]
    if h == nil or h == BAD then return end
    local pos = C.mm_SetFilePointer(h, 0, nil, 1)  -- только спросить: сдвиг на 0 от текущего места
    if pos ~= 0xFFFFFFFF then return tonumber(pos) end
end

function Apply.ask(h, kind, len)  -- о чём угодно открытом в Windows: kind 1 имя, 2 вид; len — сколько букв с конца
    local nt, buf, got = ffi.load('ntdll'), Apply.askBuf or ffi.new('uint8_t[4096]'), ffi.new('uint32_t[1]')
    Apply.askBuf = buf
    if nt.mm_QueryObject(h, kind, buf, 4096, got) ~= 0 then return end
    local n, p = ffi.cast(U16P, buf)[0] / 2, ffi.cast('uint16_t**', buf + 4)[0]
    if p == nil or n < len then return end
    local t = {}
    for i = n - len, n - 1 do t[#t + 1] = string.char(band(p[i], 255)) end
    return table.concat(t)
end

-- Два окна игры сразу. Причины (GTA_PLUGIN_SDK и BankLoaderSem) те же, что лечит плагин ModLoaderMultiprocess (blast.hk/threads/257942).
-- Плагин меняет имена при запуске, а скрипт загружается позже, поэтому убирает уже созданные. Если плагин стоит, менять нечего.
-- Два потока загрузки будят семафорами с именем, одним на все окна: чтение с диска в самой GTA (CdStream) и звуки в std.bank.dll
-- ModLoader (BankLoaderSem). Сигнал второго окна будит поток первого: второе ждёт свои файлы вечно и зависает на загрузке, а поток
-- первого берёт задание номер -1 из пустой очереди и лезет в чужую память.
-- Поправка: при пустой очереди поток просто засыпает снова (две команды в начале его круга), а семафор меняем на безымянный.
-- Спящего на старом будим вхолостую, и за следующим сигналом он приходит уже к новому.
-- true сделано, false другая версия, nil сейчас идёт загрузка, спросить ещё раз.
function Apply.unname(at, want, hole, code, first, last)
    local old = at[0]
    if old == nil or Apply.ask(old, 2, 9) ~= 'Semaphore' then return false end
    if Apply.ask(old, 1, #want + 1) ~= '\\' .. want then return true end  -- имени уже нет: CdStream, например, лечит SilentPatch
    if not Apply.same(hole, 'EB E3') then
        if not Apply.same(hole, code) then return false end
        local prot = ffi.new('uint32_t[1]')
        if C.mm_VirtualProtect(hole, 2, 0x40, prot) == 0 then return false end
        ffi.cast(U16P, hole)[0] = 0xE3EB  -- jmp на начало круга
        C.mm_VirtualProtect(hole, 2, prot[0], prot)
    end
    if first[0] ~= last[0] then return end  -- задания с сигналами на старом семафоре: пусть доделает
    local new = C.mm_CreateSemaphore(nil, 0, 0x33, nil)
    if new == nil then return false end
    at[0] = new
    C.mm_ReleaseSemaphore(old, 1, nil)
    C.mm_CloseHandle(old)
    return true
end

function Apply.fixStream()  -- поток чтения с диска
    if tonumber(ffi.cast('uint32_t', C.mm_GetModule(nil))) ~= 0x400000 then return false end
    if not Apply.same(ffi.cast(U8P, 0x406570), 'A1 04 40 8E 00 6A FF 50 FF 15 88 80 85 00 A1 F0 3F 8E 00') then return false end
    return Apply.unname(ffi.cast('void**', 0x8E4004), 'CdStream', ffi.cast(U8P, 0x40658B), '83 C8 FF EB 09', ffi.cast(I32P, 0x8E3FF0), ffi.cast(I32P, 0x8E3FF4))
end

function Apply.fixBank()  -- поток звуков ModLoader
    local base = ffi.cast(U8P, C.mm_GetModule('std.bank.dll'))
    if base == nil then return true end  -- плагин выключен, звуки грузит сама игра
    local pe = base + ffi.cast(I32P, base + 0x3C)[0]
    if u32(pe, 8) ~= 0x58278F53 or u32(pe, 0x50) ~= 0x4F000 then return false end
    if ffi.cast('void**', base + 0x46280)[0] == nil then return true end
    return Apply.unname(ffi.cast('void**', base + 0x46280), 'BankLoaderSem', base + 0x595B, '83 C9 FF EB 09', ffi.cast(I32P, base + 0x46274), ffi.cast(I32P, base + 0x46278))
end

-- Ошибка ModLoader 0.3.7 (Plugin SDK): список страниц меню лежит в общей памяти Windows с именем GTA_PLUGIN_SDK, одним на все
-- окна, а внутри адрес из первого окна. Второе окно берёт чужой адрес и падает при запуске (modloader.asi+0xA34E).
-- Убираем имя: сама память этому окну остаётся, а следующее её уже не найдёт и заведёт свою. Имя живёт, пока его держит
-- хоть один плагин окна (кроме ModLoader это, например, shadows.asi), поэтому обходим все открытые файлы процесса.
function Apply.fixWindows(want)
    local base = Apply.loader()
    if not base then return false end
    want = want or 'GTA_PLUGIN_SDK'
    local ask = Apply.ask
    local pair, others = ffi.cast('void**', base + 0xA6EE8), 0  -- у ModLoader: файл в памяти и его адрес
    for v = 4, 0x10000, 4 do
        local h = ffi.cast('void*', v)
        if ask(h, 2, 7) == 'Section' and ask(h, 1, #want + 1) == '\\' .. want then
            C.mm_CloseHandle(h)
            local mine = C.mm_CreateMapping(BAD, nil, 4, 0, 1024, nil)  -- Windows отдаёт тот же номер: владелец потом закроет его как свой
            if pair[0] == h then pair[0] = mine else others = others + 1 end
        end
    end
    if others > 0 and pair[0] ~= nil then  -- при выходе память освобождает последний владелец: пусть это будет не ModLoader, иначе выйдет дважды
        local h = pair[0]
        pair[0] = nil
        C.mm_CloseHandle(h)
    end
    return true
end
if jit then jit.off(Apply.logPos); jit.off(Apply.fixWindows, true); jit.off(Apply.ask, true); jit.off(Apply.unname); jit.off(Apply.fixStream); jit.off(Apply.fixBank) end

function Apply.same(p, hex)  -- те ли байты лежат по адресу; ?? — любой
    local i = 0
    for h in hex:gmatch('%S+') do
        if h ~= '??' and p[i] ~= tonumber(h, 16) then return false end
        i = i + 1
    end
    return true
end

function Apply.jump(from, to)  -- jmp to
    from[0] = 0xE9
    ffi.cast('int32_t*', from + 1)[0] = ffi.cast('int32_t', to) - ffi.cast('int32_t', from + 5)
end

-- Ошибка ModLoader 0.3.7 (watcher.cpp, RegisterNotification): за папкой следит отдельный поток, и список изменений
-- у него общий с игрой. Для всех файлов он берёт блокировку, а для modloader.ini забыли: если игра в этот миг
-- забирает список, память портится и игра может упасть. Добавляем недостающие вход и выход из блокировки.
-- true исправлено, false другая версия, nil поток сейчас занят, спросить ещё раз.
function Apply.fixWatch()
    if Apply.watchFixed ~= nil then return Apply.watchFixed end
    local base, same, jump = Apply.loader(), Apply.same, Apply.jump
    if not base then Apply.watchFixed = false; return false end
    local a, b = base + 0x3F63E, base + 0x3F68B  -- начало и конец куска без блокировки
    if a[0] == 0xE9 and b[0] == 0xE9 then Apply.watchFixed = true; return true end  -- исправлено до перезагрузки скрипта
    local at = tonumber(ffi.cast('uint32_t', base))
    local mutex, enter, leave, flag = at + 0xA733C, at + 0x770A4, at + 0x770A8, at + 0xA7300
    if not (same(a, '8D 45 0B C6 45 0B 02 50 68') and same(b, 'B8 ?? ?? ?? ?? F0 09 08 8D 8D 7C FF FF FF') and u32(b, 1) == flag
        -- соседняя функция, где блокировка есть: те же ли в ней адреса
        and same(base + 0x3F31C, '68') and u32(base, 0x3F31D) == mutex and same(base + 0x3F32F, 'FF 15') and u32(base, 0x3F331) == enter
        and same(base + 0x3F46E, 'FF 15') and u32(base, 0x3F470) == leave) then Apply.watchFixed = false; return false end
    local stub = Apply.stub or ffi.cast('uint8_t*', C.mm_VirtualAlloc(nil, 4096, 0x3000, 0x40))  -- живёт до выхода из игры
    if stub == nil then Apply.watchFixed = false; return false end
    Apply.stub = stub
    local p = stub
    local function put(hex) for h in hex:gmatch('%S+') do p[0] = tonumber(h, 16); p = p + 1 end end
    local function num(v) ffi.cast('uint32_t*', p)[0] = v; p = p + 4 end
    put('68'); num(mutex); put('FF 15'); num(enter)          -- EnterCriticalSection(&mutex)
    put('8D 45 0B C6 45 0B 02'); jump(p, a + 7)              -- вытесненные команды и обратно
    local out = stub + 64
    p = out
    put('B8'); num(flag); put('F0 09 08')                    -- вытесненные команды
    put('68'); num(mutex); put('FF 15'); num(leave); jump(p, b + 8)

    local size = 0x3F693 - 0x3F63E
    local old = ffi.new('uint32_t[1]')
    if C.mm_VirtualProtect(a, size, 0x40, old) == 0 then Apply.watchFixed = false; return false end
    -- менять код можно, только пока поток спит в ожидании изменений: тогда его чтение папки ещё не завершено (STATUS_PENDING)
    local thread = ffi.cast('void**', base + 0xA731C)[0]
    local idle = thread == nil
    if idle then jump(a, stub); jump(b, out)
    elseif C.mm_SuspendThread(thread) ~= 0xFFFFFFFF then
        local ctx = ffi.new('uint32_t[256]')
        ctx[0] = 0x10001
        idle = C.mm_GetThreadContext(thread, ctx) ~= 0 and u32(base, 0xA7324) == 0x103  -- запрос состояния дожидается остановки
        if idle then jump(a, stub); jump(b, out) end
        C.mm_ResumeThread(thread)
    end
    C.mm_VirtualProtect(a, size, old[0], old)
    if idle then Apply.watchFixed = true; return true end
end
if jit then jit.off(Apply.fixWatch) end

-- Страница Mod Loader в меню Esc останавливает слежение и запускает снова только при выходе через «Назад».
-- Если оно так и осталось выключенным, правки ini никто не увидит: запускаем тем же способом, что и сам ModLoader.
function Apply.wakeWatch()
    local base = Apply.loader()
    if not base or isPauseMenuActive() or u32(base, 0xA731C) ~= 0 then return end   -- hThread
    if base[0xA70CC] == 0 or base[0xA70D1] == 0 then return end                      -- ModLoader работает, AutoRefresh включён
    if not Apply.same(base + 0x3F7C0, '55 8B EC 64 A1') or u32(base, 0xED6E) ~= tonumber(ffi.cast('uint32_t', base)) + 0xA7070 then return end
    ffi.cast('void(__thiscall*)(void*)', base + 0x3F7C0)(base + 0xA7070)
    log(u8:decode('слежение ModLoader за папкой было остановлено, запущено снова'))
end
if jit then jit.off(Apply.wakeWatch) end

-- Ошибка ModLoader 0.3.7: если в любом моде есть файл .ide, при обновлении перечитываются все списки моделей игры,
-- и у деталей тюнинга стираются тип и признак «заменяет штатную деталь». Следующая машина с тюнингом роняет игру (0x7F0BF7).
-- Два шага: игра больше не трогает эти признаки при повторном чтении, а уже стёртые восстанавливаем по именам деталей.
-- Правила имён те же, что в самой игре (CAtomicModelInfo::SetupVehicleUpgradeFlags, 0x4C4570): тип, заменяет ли деталь.
local UPGRADE = {
    bnt_ = { 0 }, bntl_ = { 1 }, bntr_ = { 2 }, spl_ = { 6 }, wg_l_ = { 8 }, wg_r_ = { 9 }, fbb_ = { 10 }, bbb_ = { 11 }, lgt_ = { 12 },
    rf_ = { 14 }, nto_ = { 15 }, hydralics = { 16 }, stereo = { 17 },
    chss_ = { 1, true }, wheel_ = { 2, true }, exh_ = { 19, true }, fbmp_ = { 12, true }, rbmp_ = { 13, true },
    misc_a_ = { 20, true }, misc_b_ = { 21, true }, misc_c_ = { 22, true },
}
function Apply.nameKey(s)  -- CKeyGen::GetUppercaseKey
    local h = -1
    for i = 1, #s do
        h = bit.bxor(h, s:upper():byte(i))
        for _ = 1, 8 do h = bit.bxor(rshift(h, 1), band(h, 1) ~= 0 and 0xEDB88320 or 0) end
    end
    return h % 4294967296
end

function Apply.fixTuning(infos, code)  -- адреса передаёт только стенд; ответ: сколько деталей починено или nil
    infos, code = infos or 0xA9B0C8, code or 0x5B3B30
    if not Apply.stand and tonumber(ffi.cast('uint32_t', C.mm_GetModule(nil))) ~= 0x400000 then return end
    local at = ffi.cast('uint8_t*', code)
    if at[0] == 0xE9 then  -- исправлено до перезагрузки скрипта? У другой игры здесь может быть что угодно
        if not Apply.same(at + 5, '90 74 06 80 4A 13 01 EB 04 80 62 13 FE') then return end
    else
        if not Apply.same(at, '83 C4 08 F6 C3 01 74 06 80 4A 13 01 EB 04 80 62 13 FE') then return end
        local stub = ffi.cast('uint8_t*', C.mm_VirtualAlloc(nil, 4096, 0x3000, 0x40))  -- живёт до выхода из игры
        if stub == nil then return end
        local n = 0
        -- add esp, 8; деталь тюнинга (test byte [edx+13h], 80h)? тогда pop ebx, ret; иначе test bl, 1 и дальше как было
        for h in ('83 C4 08 F6 42 13 80 75 08 F6 C3 01 E9 00 00 00 00 5B C3'):gmatch('%S+') do stub[n] = tonumber(h, 16); n = n + 1 end
        Apply.jump(stub + 12, at + 6)
        local old = ffi.new('uint32_t[1]')
        if C.mm_VirtualProtect(at, 6, 0x40, old) == 0 then return end
        Apply.jump(at, stub)
        at[5] = 0x90
        C.mm_VirtualProtect(at, 6, old[0], old)
    end
    local f, fixed = io.open(GAME .. '\\data\\maps\\veh_mods\\veh_mods.ide', 'r'), 0
    if not f then return 0 end
    for line in f:lines() do
        local id, name = line:match('^%s*(%d+)%s*,%s*([%w_]+)')
        id, name = tonumber(id), name and name:lower()
        local rule = name and (UPGRADE[name] or UPGRADE[name:match('^wg_[lr]_') or name:match('^misc_[abc]_') or name:match('^%a+_') or ''])
        if rule and id < 20000 then
            local info = ffi.cast('uint32_t*', infos)[id]
            if info ~= 0 then
                info = ffi.cast('uint8_t*', info)
                local flags = ffi.cast('uint16_t*', info + 0x12)
                -- 0x8000 игра ставит сама тем деталям, что есть в carmods.dat; остальные не наше дело
                if flags[0] >= 0x8000 and u32(info, 4) == Apply.nameKey(name) then
                    local want = band(flags[0], 0x82FF) + rule[1] * 1024 + (rule[2] and 0x100 or 0)
                    if want ~= flags[0] then flags[0] = want; fixed = fixed + 1 end
                end
            end
        end
    end
    f:close()
    return fixed
end
if jit then jit.off(Apply.fixTuning) end

-- Ошибка ModLoader 0.3.7: при смене hud.txd на ходу std.fx.dll сначала выгружает старый набор текстур,
-- а потом просит радар взять из него иконки. Игра читает случайную память и может упасть (0x7F39FB).
-- Меняем порядок в памяти: сначала отпустить 64 иконки радара, потом выгрузить набор.
-- Новые иконки ModLoader загружает сам, вторым вызовом после чтения нового файла.
function Apply.fixHud()
    if Apply.hudFixed ~= nil then return Apply.hudFixed end
    local base = ffi.cast('uint8_t*', C.mm_GetModule('std.fx.dll'))
    if base == nil then return false end
    Apply.hudFixed = false
    local same = Apply.same
    local pe = base + ffi.cast('int32_t*', base + 0x3C)[0]
    if u32(pe, 8) ~= 0x58278F5C or u32(pe, 0x50) ~= 0x67000 then return false end
    local at = base + 0x11250
    if same(at, 'E8 ?? ?? ?? ?? 50 90 90 90 90 90 90 90 90 90') then Apply.hudFixed = true; return true end  -- уже исправлено до перезагрузки скрипта
    if not same(at, 'FF D0 8D 45 F0 50 E8 ?? ?? ?? ?? 8B 00 FF D0') then return false end
    -- та ли это игра: gta_sa 1.0 US
    if not same(ffi.cast('uint8_t*', 0x5827EA), 'BF 50 A2 BA 00 BE 20 07 8D 00') or not same(ffi.cast('uint8_t*', 0x588868), '68 6C 69 86 00')
        or not same(ffi.cast('uint8_t*', 0x727240), '56 8B F1 8B 06 85 C0') then return false end
    local code = '56 BE 50 A2 BA 00 '                                -- push esi; mov esi, RadarBlipSprites
        .. '8B CE B8 40 72 72 00 FF D0 '                             -- CSprite2d::Delete(esi)
        .. '83 C6 04 81 FE 50 A3 BA 00 7C EC 5E '                    -- и так все 64
        .. 'B8 50 88 58 00 FF E0'                                    -- jmp CHud::Shutdown
    local stub = ffi.cast('uint8_t*', C.mm_VirtualAlloc(nil, 4096, 0x3000, 0x40))  -- живёт до выхода из игры
    if stub == nil then return false end
    local n = 0
    for h in code:gmatch('%S+') do stub[n] = tonumber(h, 16); n = n + 1 end
    local old = ffi.new('uint32_t[1]')
    if C.mm_VirtualProtect(at, 15, 0x40, old) == 0 then return false end
    at[0] = 0xE8
    ffi.cast('int32_t*', at + 1)[0] = ffi.cast('int32_t', stub) - ffi.cast('int32_t', at + 5)
    at[5] = 0x50  -- push eax: стек дальше чистится за четыре вызова
    for i = 6, 14 do at[i] = 0x90 end
    C.mm_VirtualProtect(at, 15, old[0], old)
    Apply.hudFixed = true
    return true
end

-- Анимации (.ifp). ModLoader подставляет новый файл, но уже загруженный набор не перечитывает
-- (в stream_refresh.cpp AnimFile пропущен), и до выхода из игры остаётся старый. Перечитываем сами функциями игры.
-- Выгружать набор можно, только пока его никто не проигрывает: у идущей анимации остались бы ссылки на удалённые кадры.
local BLOCKS, HIERS, INFO = 0xB5D4A0, 0xB4EA40, 0x8E4CC0
local IFP0, MAXANIMS = 25575, 2500
local function ptr(a) return ffi.cast('uint8_t*', a) end
local function i32(a) return ffi.cast('int32_t*', a)[0] end

function Apply.animGame()  -- функции gta_sa 1.0 US; если код другой, не трогаем ничего
    if Apply.game ~= nil then return Apply.game end
    Apply.game = false
    if tonumber(ffi.cast('uint32_t', C.mm_GetModule(nil))) ~= 0x400000 then return false end
    for a, hex in pairs({
        [0x4087E0] = '53 8B 5C 24 0C 55 8B 6C', [0x4089A0] = '56 8B 74 24 08 57 8D 3C', [0x409C10] = '56 8B 74 24 08 8D 04 B6',
        [0x40EA10] = 'E9 49 BA FF FF 56 33 F6', [0x4D3F40] = 'A1 28 EA B4 00 53 55 56', [0x4D47F0] = '55 8B EC 83 E4 F8 6A FF',
        [0x4D3CDA] = 'BD CC A5 8A 00', [0x408A91] = '81 FE 9B 64 00 00', [0x408A99] = '8D 96 19 9C FF FF',
    }) do
        local i = 0
        for h in hex:gmatch('%S+') do
            if ptr(a)[i] ~= tonumber(h, 16) then return false end
            i = i + 1
        end
    end
    Apply.game = {
        request = ffi.cast('void (__cdecl*)(int, int)', 0x4087E0),  -- CStreaming::RequestModel
        remove = ffi.cast('void (__cdecl*)(int)', 0x4089A0),        -- CStreaming::RemoveModel
        release = ffi.cast('void (__cdecl*)(int)', 0x409C10),       -- CStreaming::SetMissionDoesntRequireModel
        all = ffi.cast('void (__cdecl*)(int)', 0x40EA10),           -- CStreaming::LoadAllRequestedModels
    }
    return Apply.game
end

function Apply.animBlock(name)  -- номер набора по имени файла без расширения
    name = name:lower():sub(1, 16)
    for i = 0, i32(0xB4EA30) - 1 do
        if cstr(ptr(BLOCKS + i * 32), 16):lower() == name then return i end
    end
end

function Apply.animNames(src)  -- имя набора, имена анимаций и их число внутри файла ANP3
    local f = File.open(src)
    if not f then return end
    local b = alloc(src.size)
    local ok, block, names, n = pcall(function()
        if src.size < 36 or not f:read(0, src.size, b) or ffi.string(b, 4) ~= 'ANP3' then return end
        local block, count, at, names = cstr(b + 8, 24), u32(b, 32), 36, {}
        if #block > 23 then return end
        for _ = 1, count do
            if at + 36 > src.size then return end
            local name, objects, data, used = cstr(b + at, 24), u32(b, at + 24), u32(b, at + 28), 0
            if #name > 23 or data > src.size then return end
            names[name:lower()] = true
            at = at + 36
            for _ = 1, objects do  -- игра выделяет место по data, а читает по числу кадров: если они врут, испортит память
                if at + 36 > src.size then return end
                local frames = u32(b, at + 28) * (({ 20, 32, 10, 16 })[u32(b, at + 24)] or 0)
                at, used = at + 36 + frames, used + frames
                if used > data or at > src.size then return end
            end
        end
        return block, names, count
    end)
    free(b)
    f:close()
    if ok then return block, names, n end
end

function Apply.animSource(file, id)  -- откуда игра возьмёт набор сейчас: из мода или из img
    local info = ptr(INFO + id * 20)
    local at, blocks = u32(info, 8), u32(info, 12)
    if at == 0 then  -- так ModLoader помечает файл из мода
        local best
        for _, m in ipairs(Mods.list) do if m.on and m.set[file] and (not best or stronger(m, best)) then best = m end end
        local f = best and best.set[file]
        if not f or math.ceil(f.size / 2048) ~= blocks then return end
        return { path = f.path, base = 0, size = f.size }
    end
    local img = cstr(ptr(0x8E48D8 + info[7] * 0x30), 40)
    if img == '' then return end
    return { path = img:find(':', 1, true) and img or GAME .. '\\' .. img, base = at * 2048, size = blocks * 2048 }
end

function Apply.animNeeds(block, names)  -- все ли анимации, которые спросит игра, есть в файле
    for i = 0, i32(0xB4EA28) - 1 do
        local d = 0x8AA5CC + i * 0x30
        if cstr(ptr(d - 0x14), 16):lower() == block then
            local list = ffi.cast('char**', i32(d + 4))
            for j = 0, i32(d) - 1 do
                local s = list[j] ~= nil and ffi.string(list[j]):lower() or ''
                if s ~= '' and not names[s] then return false end
            end
        end
    end
    return true
end

function Apply.animBusy(first, count)  -- проигрывает ли её сейчас кто-нибудь: люди, машины, предметы
    local lo, hi, off = HIERS + first * 24, HIERS + (first + count) * 24, i32(0xB5F878)
    for _, q in ipairs({ { 0xB74490, 0x7C4 }, { 0xB74494, 0xA18 }, { 0xB7449C, 0x19C } }) do
        local pool = i32(q[1])
        if pool ~= 0 then
            local list, flags = i32(pool), ptr(i32(pool + 4))
            for i = 0, i32(pool + 8) - 1 do
                local clump = flags[i] < 128 and i32(list + i * q[2] + 0x18) or 0
                if clump ~= 0 and ptr(clump)[0] == 2 then  -- 2 = модель из нескольких частей, только у таких есть анимации
                    local data = i32(clump + off)
                    local link = data ~= 0 and i32(data) or 0
                    while link ~= 0 do
                        local h = i32(link + 0x10)
                        if h >= lo and h < hi then return true end
                        link = i32(link)
                    end
                end
            end
        end
    end
    return false
end

function Apply.animReload(file)  -- 'python.ifp' -> true готово, nil подождать, false только после перезапуска
    local game = Apply.animGame()
    if not game or file == 'ped.ifp' then return false end
    local name = file:gsub('%.ifp$', '')
    local index = Apply.animBlock(name)
    if not index then return false end
    local id, block = IFP0 + index, ptr(BLOCKS + index * 32)
    local info, nums = ptr(INFO + id * 20), ffi.cast('int32_t*', block + 0x14)  -- nums: первая анимация, количество
    if info[16] > 1 then game.all(0) end   -- уже читается: пусть дочитает
    if info[16] == 0 then return true end  -- не загружен: игра сама возьмёт новый файл, когда понадобится
    if info[16] ~= 1 or block[0x10] == 0 then return nil end
    if Apply.animBusy(nums[0], nums[1]) then return nil end

    local src = Apply.animSource(file, id)
    if not src then return false end
    local inner, names, count = Apply.animNames(src)
    if not inner or count < 1 or inner:lower():sub(1, 16) ~= name:sub(1, 16) or not Apply.animNeeds(name:sub(1, 16), names) then return false end
    -- игра помнит количество от первой загрузки и по нему читает файл, поэтому его надо поправить
    Apply.animRoom = Apply.animRoom or {}
    local first = nums[0]
    local room = max(Apply.animRoom[first] or 0, nums[1])
    if count > room and i32(0xB4EA2C) + count > MAXANIMS then return false end

    game.all(0)  -- чтобы в очереди не осталось ничего чужого
    if info[16] ~= 1 then return nil end
    local refs, flags = ffi.cast('int16_t*', block + 0x12), info[6]
    local used, keep = refs[0], bit.band(flags, 0x0E)
    game.remove(id)
    Apply.animRoom[first] = room
    nums[1] = count > room and 0 or count  -- 0: игра выделит новое место в конце таблицы
    game.request(id, keep ~= 0 and flags or bit.bor(flags, 2))
    game.all(0)
    refs[0] = refs[0] + used  -- кто держал набор раньше, держит и дальше
    if keep == 0 then game.release(id) end
    return info[16] == 1 and block[0x10] ~= 0
end
if jit then jit.off(Apply.animReload); jit.off(Apply.animBusy) end

function Apply.animQueue(touched)
    for name in pairs(touched or {}) do
        local m = Mods.byName[name]
        for file in pairs(m and m.set or {}) do
            if file:find('%.ifp$') and file ~= 'ped.ifp' then  -- ped.ifp меняет Apply.pedSync
                Apply.anims = Apply.anims or {}
                Apply.anims[file] = true
            end
        end
    end
end

function Apply.animStep()  -- раз в кадр из main
    if not Apply.anims or Apply.wait or now() - (Apply.animAt or 0) < 0.1 then return end
    Apply.animAt = now()
    for file in pairs(Apply.anims) do
        local ok, done = pcall(Apply.animReload, file)
        if not ok then log(file .. ': ' .. tostring(done)); done = false end
        if done ~= nil then
            Apply.anims[file] = nil
            log(file .. ': ' .. u8:decode(done and 'анимация обновлена на ходу' or 'на ходу не сменить, нужен перезапуск'))
            if not done then
                for _, m in ipairs(Mods.list) do if m.set[file] then m.restart = m.restart or 'anim' end end
                Apply.say(L'Эта анимация сменится только после перезапуска игры', true)
            elseif Apply.animSaid then Apply.say(L'Анимация сменилась') end
        elseif not Apply.animSaid then
            Apply.animSaid = true
            Apply.say(L'Анимация сейчас проигрывается: сменится, как только закончится')
        end
    end
    if not next(Apply.anims) then Apply.anims, Apply.animSaid = nil, nil end
end

------------------------------------------------------------------------ эффекты и карта без перезапуска
-- Эти файлы ModLoader после загрузки игры не меняет совсем (no_reinstall), поэтому меняем их сами функциями игры.
local function word(a) return ffi.cast(U32P, a) end
local function call(sig, a)  -- каждый ffi.cast к функции навсегда занимает место в таблице типов LuaJIT (их 65536), поэтому запоминаем
    local key = sig .. a
    local f = Apply.calls[key]
    if not f then f = ffi.cast(sig, a); Apply.calls[key] = f end
    return f
end
Apply.calls = {}
-- Ускоритель LuaJIT в обходе списков игры иногда читает элемент за концом списка (на стенде такая проверка падала
-- в 6 запусках из 20). Поэтому всё, что ходит по памяти игры, выполняется обычным способом.
if jit then for _, f in ipairs({ word, ptr, i32 }) do jit.off(f) end end

function Apply.keep(name, value)  -- память, которая переживает перезагрузку скрипта, но не выход из игры
    name = name .. tonumber(C.mm_GetPid())  -- перезапущенная игра может унаследовать переменные старой
    if value then C.mm_SetEnv(name, value); return end
    local n = 32767
    local b = ffi.new('char[?]', n)
    local got = C.mm_GetEnv(name, b, n)
    return got > 0 and got < n and ffi.string(b, got) or nil
end

function Apply.engine()  -- gta_sa 1.0 US и нужные функции на месте?
    if Apply.engineOk ~= nil then return Apply.engineOk end
    Apply.engineOk = false
    if not Apply.exeMapped and tonumber(ffi.cast('uint32_t', C.mm_GetModule(nil))) ~= 0x400000 then return false end
    for a, hex in pairs({
        [0x49E660] = '83 EC 0C 56 6A 01 6A 00', [0x49E850] = '56 8B F1 8B 06 50 B9 80', [0x5C1F50] = '6A FF 68 BE D5 83 00 64',
        [0x5C2420] = '81 EC 00 02 00 00 53 55', [0x4A9360] = '81 EC 80 00 00 00 56 57', [0x4AB240] = 'E9 BB D6 08 00', [0x4AB250] = 'E9 5B D7 08 00',
        [0x4AB260] = 'E9 6B D7 08 00', [0x731C80] = '8B 0D 0C 80 C8 00 56 E8', [0x7320B0] = '8B 44 24 08', [0x731A00] = '8B 0D 0C 80 C8 00 8B 51',
        [0x7316A0] = 'E8 EB 23 0C 00', [0x7316B0] = 'A1 10 80 C8 00 50', [0x7319C0] = '8B 0D 0C 80 C8 00 8B 51',
        [0x538690] = '83 EC 40 8D 44 24 3C 50', [0x538440] = '64 A1 00 00 00 00 6A FF', [0x5B51E0] = '53 56 8B 35 D8 C0 BC 00',
        [0x563220] = '56 8B 74 24 08 8B 46 18', [0x563280] = '56 8B 74 24 08 8B 06 8B',
    }) do if not Apply.same(ptr(a), hex) then return false end end
    Apply.engineOk = true
    return true
end

function Apply.winner(file)  -- чей файл стоит сейчас
    local best
    for _, m in ipairs(Mods.list) do if m.on and m.set[file] and (not best or stronger(m, best)) then best = m end end
    return best and best.set[file], best
end

-- Эффекты. Авторы ModLoader не стали менять их на ходу: если удалить старые, у всего, что сейчас дымит и горит,
-- останутся ссылки в пустоту. Мы ничего не удаляем. Игра ищет эффект по имени и берёт первый подходящий в списке,
-- поэтому новый набор ставится в начало, а старый остаётся за ним и спокойно доигрывает. Возврат к набору, который
-- уже был, это перестановка в списке, без чтения файлов. Остаток памяти возвращается при выходе из игры.
local FXMAN, FXGAME, FXPOOL = 0xA9AE80, 0xA9AE00, 0xA9AF2C

local function fileKey(path)
    local a = lfs.attributes(path)
    return a and a.mode == 'file' and path:lower() .. '*' .. a.size .. '*' .. a.modification
end

function Apply.booted(file)  -- какой файл ModLoader поставил при запуске игры: по началу его лога
    local f = io.open(MLLOG, 'rb')
    if not f then return end
    local found, profiles = nil, 0
    for line in f:lines() do
        if line:find('Reading profile named', 1, true) then
            profiles = profiles + 1
            if profiles > 1 then break end
        end
        local p = line:match('^%s*Installing file "([^"]+)"')
        if p and p:lower():match('[^\\]+$') == file then found = GAME .. '\\' .. p end
    end
    f:close()
    return found or profiles > 0 and '' or nil  -- '': при запуске был файл самой игры
end

function Apply.fxSets()  -- наборы по порядку списка: ключ, первый, последний, количество
    local list, sets, total = word(FXMAN), {}, 0
    for key, a, b, n in (Apply.keep('ModMenuFx') or ''):gmatch('([^\t\n]+)\t(%d+)\t(%d+)\t(%d+)\n') do
        sets[#sets + 1] = { key = key, first = tonumber(a), last = tonumber(b), count = tonumber(n) }
        total = total + tonumber(n)
    end
    if #sets == 0 then  -- первый раз: в списке то, с чем игра запустилась
        local fxp, txd = Apply.booted('effects.fxp'), Apply.booted('effectspc.txd')
        local key = fxp and txd and (fileKey(fxp ~= '' and fxp or GAME .. '\\models\\effects.fxp') or '?') .. '|'
            .. (fileKey(txd ~= '' and txd or GAME .. '\\models\\effectsPC.txd') or '?') or '?'
        sets[1] = { key = key, first = list[0], last = list[1], count = list[2] }
        total = list[2]
    end
    if list[0] == 0 or sets[1].first ~= list[0] or sets[#sets].last ~= list[1] or total ~= list[2] then return end  -- список менял кто-то ещё
    return sets
end

function Apply.fxOrder(sets)  -- связать наборы в один список: у звена +0 предыдущее, +4 следующее
    local list, total, keep = word(FXMAN), 0, {}
    for i, s in ipairs(sets) do
        word(s.first)[0] = i > 1 and sets[i - 1].last or 0
        word(s.last)[1] = i < #sets and sets[i + 1].first or 0
        total = total + s.count
        keep[i] = s.key .. '\t' .. s.first .. '\t' .. s.last .. '\t' .. s.count .. '\n'
    end
    list[0], list[1], list[2] = sets[1].first, sets[#sets].last, total
    Apply.keep('ModMenuFx', table.concat(keep))
end

-- Целый ли файл: недокачанный игра читала бы в пустоту. Ещё сверяем обещанное число частей с тем, что в файле есть:
-- игра верит обещанному и от лишнего падает.
function Apply.fxCheck(path)
    if #path > 250 or (lfs.attributes(path, 'size') or 1e9) > 0x2000000 then return false end
    local f = io.open(path, 'rb')
    if not f then return false end
    local text = f:read('*a')
    f:close()
    if text:sub(1, 16) ~= 'FX_PROJECT_DATA:' or not text:find('FX_PROJECT_DATA_END:', -200, true) then return false end
    local left = { PRIMS = 0, INFOS = 0, KEYS = 0 }
    for line in text:gmatch('[^\r\n]+') do
        if #line > 250 then return false end
        local k, n = line:match('^%s*NUM_(%u+):%s*(%d+)')
        if left[k] then
            if left[k] ~= 0 then return false end
            left[k] = tonumber(n)
        else
            k = line:find('^%s*FX_KEYFLOAT_DATA') and 'KEYS' or line:find('^%s*FX_PRIM_EMITTER_DATA') and 'PRIMS' or line:find('^%s*FX_INFO_%w+_DATA') and 'INFOS'
            if k then left[k] = left[k] - 1 end
        end
    end
    return left.PRIMS == 0 and left.INFOS == 0 and left.KEYS == 0
end

-- Можно ли отдать txd функции игры 0x7320B0. Она собирает путь в буфере на 256 знаков, ждёт недоступный файл вечно,
-- а картинку кладёт на место, рассчитанное по её сторонам: слишком большая испортила бы память.
function Apply.txdFine(path)
    local size = lfs.attributes(path, 'size')
    if not size or #path > 250 then return false end
    local ok, fine = pcall(function()
        local src = { path = path, base = 0, size = size }
        local list = readTxd(src)
        if #list == 0 then return false end
        local f, b, good = File.open(src), ffi.new('uint8_t[4]'), true
        for _, t in ipairs(list) do
            local pal = band(t.raster, 0x2000) ~= 0 and 256 or band(t.raster, 0x4000) ~= 0 and 16 or 0
            local pos, w, h = t.at + pal * 4, t.w, t.h
            local bpp = (pal > 0 or t.depth == 4) and 8 or t.depth
            for i = 1, t.levels do
                if i > 1 and w == 1 and h == 1 or not f:read(pos, 4, b) then good = false; break end
                if i > 1 then w, h = max(1, floor(w / 2)), max(1, floor(h / 2)) end
                local n = u32(b, 0)
                if n > (t.block and floor((w + 3) / 4) * floor((h + 3) / 4) * t.block or w * h * bpp / 8) or pos + 4 + n > size then good = false; break end
                pos = pos + 4 + n
            end
        end
        f:close()
        return good
    end)
    return ok and fine
end

-- То же для модели травы: все номера внутри, обещанное число частей равно настоящему. Незнакомые вложения не отдаём.
Apply.dffExtra = { [0x50E] = true, [0x105] = true, [0x253F2FE] = true, [0x253F2FC] = true, [0x253F2F9] = true, [0x1F] = true, [0x120] = true, [0x253F2FD] = true }
function Apply.dffFine(path)
    local size = lfs.attributes(path, 'size')
    if not size or #path > 250 or size > 0x2000000 then return false end
    local ok, fine = pcall(function()
        local f, b = File.open({ path = path, size = size }), alloc(size)
        local okR, good = pcall(function()
            local function no() error('', 0) end
            local function parts(p, lim)  -- chunks прощает секцию длиннее своего места, а здесь прощать нельзя
                for id, at, n in chunks(b, p, lim) do if u32(b, at - 8) ~= n then no() end end
                return chunks(b, p, lim)
            end
            local function extra(p, len)  -- вложения: только известные и целые
                for id, q, n in parts(p, p + len) do
                    if not Apply.dffExtra[id] or id ~= 0x50E and id ~= 0x253F2F9 and n > 64
                        or id == 0x253F2FD and (n ~= 4 or u32(b, q) ~= 0) then no() end  -- 0x253F2FD: бьющиеся предметы, у травы пусто
                end
            end
            local function materials(p, len)
                local refs, own, count = {}, 0, 0
                for id, q, n in parts(p, p + len) do
                    if id == 1 then
                        count = u32(b, q)
                        if count < 1 or count > 1024 or n ~= 4 + count * 4 then no() end
                        for k = 1, count do
                            refs[k] = ffi.cast(I32P, b + q)[k]
                            if refs[k] >= k - 1 or refs[k] < -1 then no() end
                            if refs[k] < 0 then own = own + 1 end
                        end
                    elseif id == 7 then
                        own = own - 1
                        for id2, r, n2 in parts(q, q + n) do
                            if id2 == 3 then extra(r, n2)
                            elseif id2 == 6 then
                                for id3, t, n3 in parts(r, r + n2) do if id3 == 3 then extra(t, n3) elseif id3 > 3 or n3 > 128 then no() end end
                            elseif id2 ~= 1 or n2 ~= 28 then no() end
                        end
                    else no() end
                end
                if own ~= 0 or count == 0 then no() end
                return count
            end
            if not f:read(0, size, b) or u32(b, 0) ~= 0x10 or u32(b, 4) + 12 > size then return false end
            local frames, geoms, atoms, want, wantG, named = 0, 0, 0, -1, -1, 0
            for id, p, n in parts(12, 12 + u32(b, 4)) do
                if id == 1 then want = u32(b, p)
                    if n > 4 and (u32(b, p + 4) ~= 0 or u32(b, p + 8) ~= 0) then no() end  -- лампы и камеры
                elseif id == 0x0E then
                    for id2, q, n2 in parts(p, p + n) do
                        if id2 == 1 then
                            frames = u32(b, q)
                            if frames < 1 or frames > 1024 or n2 ~= 4 + frames * 56 then no() end
                            for k = 0, frames - 1 do
                                local up = ffi.cast(I32P, b + q + 4 + k * 56 + 48)[0]
                                if up >= k or up < (k == 0 and -1 or 0) then no() end
                            end
                        elseif id2 == 3 then named = named + 1; extra(q, n2) else no() end
                    end
                elseif id == 0x1A then
                    for id2, q, n2 in parts(p, p + n) do
                        if id2 == 1 then wantG = u32(b, q)
                        elseif id2 == 0x0F then
                            local g = readGeometry(b, q, n2)
                            local count, sets, morphs = 0, 0, 0
                            for id3, r, n3 in parts(q, q + n2) do
                                if id3 == 1 then sets, morphs = band(rshift(u32(b, r), 16), 0xFF), u32(b, r + 12)
                                elseif id3 == 8 then count = materials(r, n3)
                                elseif id3 == 3 then
                                    extra(r, n3)
                                    for id4, _, n4 in parts(r, r + n3) do if id4 == 0x253F2F9 and n4 ~= 4 and n4 ~= 4 + g.nv * 4 then no() end end
                                else no() end
                            end
                            if not g.pos or g.nv > 65535 or g.nt > 65535 or sets > 2 or morphs ~= 1 then no() end
                            local t = ffi.cast(U16P, b + g.tris)
                            for i = 0, g.nt - 1 do
                                if t[i * 4] >= g.nv or t[i * 4 + 1] >= g.nv or t[i * 4 + 3] >= g.nv or t[i * 4 + 2] >= count then no() end
                            end
                            if g.bin then
                                local s, all = g.bin + 12, 0
                                if u32(b, g.bin) > 1 then no() end
                                for _ = 1, u32(b, g.bin + 4) do
                                    if s + 8 > g.binEnd then no() end
                                    local k = u32(b, s)
                                    if s + 8 + k * 4 > g.binEnd or u32(b, s + 4) >= count then no() end
                                    for i = 0, k - 1 do if u32(b, s + 8 + i * 4) >= g.nv then no() end end
                                    s, all = s + 8 + k * 4, all + k
                                end
                                if all ~= u32(b, g.bin + 8) then no() end
                            end
                            geoms = geoms + 1
                        else no() end
                    end
                elseif id == 0x14 then
                    for id2, q, n2 in parts(p, p + n) do
                        if id2 == 1 then if n2 ~= 16 or u32(b, q) >= frames or u32(b, q + 4) >= geoms then no() end
                        elseif id2 == 3 then extra(q, n2) else no() end
                    end
                    atoms = atoms + 1
                elseif id == 3 then extra(p, n)
                else no() end
            end
            return atoms > 0 and atoms == want and geoms == wantG and named == frames
        end)
        f:close(); free(b)
        return okR and good
    end)
    return ok and fine
end

function Apply.fxLoad(fxp, txd)  -- то же, что FxManager_c::LoadFxProject, но в отдельный список и отдельную память
    if not Apply.txdFine(txd) then return end
    local list, pool = word(FXMAN), word(FXPOOL)
    local size = 0x400000
    local mem = C.mm_VirtualAlloc(nil, size, 0x3000, 4)
    if mem == nil then return end
    Apply.fxSlots = (Apply.fxSlots or 0) + 1
    local slot = call('int(__cdecl*)(const char*)', 0x731C80)('mmfx' .. Apply.fxSlots)
    if call('uint8_t(__cdecl*)(int, const char*)', 0x7320B0)(slot, txd) == 0 then C.mm_VirtualFree(mem, 0, 0x8000); return end
    call('void(__cdecl*)(int)', 0x731A00)(slot)
    local file = call('void*(__cdecl*)(const char*, const char*)', 0x4AB240)(fxp, 'r')
    if file == nil then C.mm_VirtualFree(mem, 0, 0x8000); return end

    local l0, l1, l2, p0, p1, p2 = list[0], list[1], list[2], pool[0], pool[1], pool[2]
    list[0], list[1], list[2] = 0, 0, 0
    pool[0], pool[1], pool[2] = tonumber(ffi.cast('uint32_t', mem)), size, 0
    call('void(__cdecl*)()', 0x7316A0)()      -- PushCurrentTxd
    call('void(__cdecl*)(int)', 0x7319C0)(slot)
    local buf, name = ffi.new('char[256]'), ffi.cast('const char*', 0x85A6D4)
    local gets = call('uint8_t(__cdecl*)(void*, char*, int)', 0x4AB250)
    local load = call('void*(__thiscall*)(void*, const char*, void*)', 0x5C1F50)
    local function line() return gets(file, buf, 256) ~= 0 and ffi.string(buf):match('^%S+') or '' end
    line(); line()
    local word3 = line()
    while word3 == 'FX_SYSTEM_DATA:' and pool[2] < size - 0x40000 do
        load(ffi.cast('void*', FXMAN), name, file)
        line()
        word3 = line()
    end
    call('void(__cdecl*)(void*)', 0x4AB260)(file)
    call('void(__cdecl*)()', 0x7316B0)()      -- PopCurrentTxd
    local set = { first = list[0], last = list[1], count = list[2] }
    local used = floor((pool[2] + 4095) / 4096) * 4096
    list[0], list[1], list[2], pool[0], pool[1], pool[2] = l0, l1, l2, p0, p1, p2
    if word3 ~= 'FX_PROJECT_DATA_END:' or set.count == 0 then return end
    C.mm_VirtualFree(ffi.cast(U8P, mem) + used, size - used, 0x4000)  -- лишнее вернуть системе
    return set
end

function Apply.fxSync()  -- true: эффекты в игре соответствуют включённым модам
    if not Apply.engine() then return false end
    for i = 0, 16 do if word(FXGAME)[i] == 0 then return false end end  -- игра ещё не загрузилась
    local fxp, txd = Apply.winner('effects.fxp'), Apply.winner('effectspc.txd')
    fxp, txd = fxp and fxp.path or GAME .. '\\models\\effects.fxp', txd and txd.path or GAME .. '\\models\\effectsPC.txd'
    local a, b, sets = fileKey(fxp), fileKey(txd), Apply.fxSets()
    if not a or not b or not sets then return false end
    local key, at = a .. '|' .. b, nil
    if sets[1].key == key then return true end
    for i, s in ipairs(sets) do if s.key == key then at = i end end
    local set
    if at then set = table.remove(sets, at)
    else
        if not Apply.fxCheck(fxp) then return false end
        set = Apply.fxLoad(fxp, txd)
        if not set then return false end
        set.key = key
    end
    table.insert(sets, 1, set)
    Apply.fxOrder(sets)
    -- кровь, искры, дым, брызги игра создаёт один раз при запуске: пересоздаём их из нового набора
    call('void(__thiscall*)(void*)', 0x49E850)(ffi.cast('void*', FXGAME))
    call('void(__thiscall*)(void*)', 0x49E660)(ffi.cast('void*', FXGAME))
    return true
end
if jit then jit.off(Apply.fxLoad); jit.off(Apply.fxSync) end

-- Карта. Текстовый .ipl игра читает один раз при загрузке. Перечитать его целиком нельзя, зато моды обычно дописывают
-- в него свои объекты: их и ставим поверх карты или убираем. Если мод меняет саму карту, честно просим перезапуск.
-- Убранное здание не удаляется, а только вынимается из мира: на него могут остаться ссылки, да и вернуть его проще.
local BUILDINGS, OBJECTS, DUMMIES, MODELS = 0xB74498, 0xB7449C, 0xB744A0, 0xA9B0C8

function Apply.mapFiles()  -- 'vegasw.ipl' -> файл игры
    if Apply.maps then return Apply.maps end
    Apply.maps = {}
    for _, n in ipairs({ 'default.dat', 'gta.dat' }) do
        local f = io.open(GAME .. '\\data\\' .. n, 'r')
        if f then
            for line in f:lines() do
                local p = line:match('^%s*IPL%s+(.-)%s*$')
                if p then p = p:gsub('/', '\\'); Apply.maps[p:lower():match('[^\\]+$')] = GAME .. '\\' .. p end
            end
            f:close()
        end
    end
    return Apply.maps
end

function Apply.mapRead(path)  -- объекты из секции inst и текст остальных секций
    local a = lfs.attributes(path)
    if not a then return end
    Apply.mapCache = Apply.mapCache or {}
    local old, stamp = Apply.mapCache[path], a.size .. '*' .. a.modification
    if old and old.stamp == stamp then return old end
    local f = io.open(path, 'rb')
    if not f then return end
    local text, map, sect = f:read('*a'), { stamp = stamp, inst = {} }, nil
    f:close()
    local function num(s) return s and s:find('^[%d%.eE+-]+$') and tonumber(s) end  -- tonumber сам понял бы и «0x10», и «nan»
    if text:sub(1, 4) == 'bnry' then return end
    local rest = {}
    for line in text:gmatch('[^\r\n]+') do
        line = line:gsub('#.*', ''):match('^%s*(.-)%s*$')
        if line == 'end' then sect = nil
        elseif not sect then sect = line ~= '' and line or nil
        elseif line ~= '' then
            if sect == 'inst' then
                local v = {}
                for s in line:gmatch('[^,%s]+') do v[#v + 1] = s end
                local o = { id = (v[1] or ''):find('^%d+$') and tonumber(v[1]), name = (v[2] or ''):lower(), line = table.concat(v, ' ') }
                for i = 3, 11 do o[i - 2] = num(v[i]) or nil end  -- 1 интерьер, 2-4 место, 5-8 поворот, 9 дальняя модель
                local wild = #v ~= 11
                for i = 1, 9 do wild = wild or not o[i] or i > 1 and i < 9 and abs(o[i]) > 20000 end
                if wild or not o.id or o.id > 19999 or #o.name > 20 or #o.line > 200 then map.bad = true else map.inst[#map.inst + 1] = o end
            else rest[#rest + 1] = sect .. ' ' .. line:gsub('%s', '') end
        end
    end
    map.rest = table.concat(rest, '\n')
    Apply.mapCache[path] = map
    return map
end

local function near(o, x, y, z) return abs(o[2] - x) < 0.2 and abs(o[3] - y) < 0.2 and abs(o[4] - z) < 0.2 end

function Apply.mapExtra(file, path)  -- что мод дописал к карте игры; nil, если он меняет саму карту
    local base, map = Apply.mapRead(Apply.mapFiles()[file]), Apply.mapRead(path)
    if not base or not map or map.bad or map.rest ~= base.rest then return end
    if map.extra ~= nil then return map.extra or nil end
    map.extra = false
    local byId, left, extra = {}, #base.inst, {}
    for _, o in ipairs(base.inst) do byId[o.id] = byId[o.id] or {}; table.insert(byId[o.id], o) end
    for _, o in ipairs(map.inst) do
        local found
        for i, b in ipairs(byId[o.id] or {}) do if near(o, b[2], b[3], b[4]) then found = table.remove(byId[o.id], i); break end end
        if found then
            left = left - 1
            local dot = abs(o[5] * found[5] + o[6] * found[6] + o[7] * found[7] + o[8] * found[8])
            if o[1] ~= found[1] or o[9] ~= found[9] or dot < 0.999 then return end
        elseif o[9] ~= -1 then return
        else extra[#extra + 1] = o end
    end
    if left > 0 then return end
    map.extra = extra
    return extra
end

function Apply.mapFind(list)  -- объект из файла -> он же в игре
    local ids, found = {}, {}
    for _, o in ipairs(list) do ids[o.id] = ids[o.id] or {}; table.insert(ids[o.id], o) end
    for _, a in ipairs({ BUILDINGS, DUMMIES }) do
        local pool = word(word(a)[0])
        local at, flags = pool[0], ptr(pool[1])
        for i = 0, pool[2] - 1 do
            if flags[i] < 128 then
                local e = ptr(at + i * 0x38)
                local same = e[0x2E] == 0 and ids[u16(e, 0x22)]
                if same then
                    local m = u32(e, 0x14)
                    local p = ffi.cast(F32P, m ~= 0 and ptr(m + 0x30) or e + 4)
                    for _, o in ipairs(same) do
                        if not found[o] and near(o, p[0], p[1], p[2]) then found[o] = { at = at + i * 0x38, dummy = a == DUMMIES } end
                    end
                end
            end
        end
    end
    return found
end

function Apply.mapParked(set)
    if set then
        local t = {}
        for a in pairs(set) do t[#t + 1] = a end
        Apply.keep('ModMenuMap', #t > 0 and table.concat(t, ' ') or ' ')
        return
    end
    set = {}
    for a in (Apply.keep('ModMenuMap') or ''):gmatch('%d+') do set[tonumber(a)] = true end
    return set
end

function Apply.mapTouched(touched)  -- какие карты затронуты и что на них должно стоять
    local out = {}
    for file in pairs(Apply.mapFiles()) do
        local hit = false
        for _, m in ipairs(touched) do hit = hit or m.set[file] ~= nil end
        if hit then
            local plan = { ok = true, want = {}, all = {} }
            local best = Apply.winner(file)
            for _, m in ipairs(Mods.list) do
                local f = m.set[file]
                local extra = f and Apply.mapExtra(file, f.path)
                if extra then for _, o in ipairs(extra) do plan.all[#plan.all + 1] = o; if f == best then plan.want[#plan.want + 1] = o end end
                elseif f and (m.on or f == best) then plan.ok = false end
            end
            for _, m in ipairs(touched) do if m.set[file] and not Apply.mapExtra(file, m.set[file].path) then plan.ok = false end end
            out[file] = plan
        end
    end
    return out
end

local function method32(e, i, sig) return call(sig, word(word(e)[0])[i]) end

function Apply.mapPark(touched)  -- до ответа ModLoader: убрать чужое, пока файлы моделей на месте
    if not Apply.engine() then return end
    local add, remove = call('void(__cdecl*)(uint32_t)', 0x563220), call('void(__cdecl*)(uint32_t)', 0x563280)
    for file, plan in pairs(Apply.mapTouched(touched)) do
        if plan.ok then
            local found, stay, parked, n = Apply.mapFind(plan.all), {}, Apply.mapParked(), 0
            for _, o in ipairs(plan.want) do if found[o] then stay[found[o].at] = true end end
            for _, o in ipairs(plan.all) do
                local e = found[o]
                if e and not stay[e.at] and not parked[e.at] and ptr(e.at)[0x34] == 0 then  -- 0x34: для скольких зданий это дальняя модель
                    if e.dummy then  -- рядом с игроком вместо заготовки стоит живой предмет: убираем его так же, как сама игра
                        local pool = word(word(OBJECTS)[0])
                        for i = 0, pool[2] - 1 do
                            local obj = pool[0] + i * 0x19C
                            if ptr(pool[1])[i] < 128 and u32(ptr(obj), 0x170) == e.at then
                                add(e.at); remove(obj)
                                method32(obj, 0, 'void(__thiscall*)(uint32_t, int)')(obj, 1)
                            end
                        end
                    end
                    remove(e.at)
                    method32(e.at, 8, 'void(__thiscall*)(uint32_t)')(e.at)  -- DeleteRwObject
                    parked[e.at] = true
                    n = n + 1
                end
            end
            Apply.mapParked(parked)
            if n > 0 then log(file .. ': ' .. u8:decode('убрано с карты объектов: ') .. n) end
        end
    end
end

function Apply.mapCol(o)  -- столкновения новой модели: в файле бывает номер 0, и тогда игра их не находит
    for _, m in ipairs(Mods.list) do
        if m.on then
            for _, f in ipairs(m.files) do
                if f.ext == 'col' and f.size < 0x1000000 then
                    local h = io.open(f.path, 'rb')
                    local s, at = h and h:read('*a') or '', 1
                    if h then h:close() end
                    while at + 31 <= #s and s:sub(at, at + 2) == 'COL' do
                        local a, b, c, d = s:byte(at + 4, at + 7)
                        local size = a + b * 256 + c * 65536 + d * 16777216 + 8
                        if size < 32 or at + size - 1 > #s then break end
                        if s:sub(at + 8, at + 29):match('^[^%z]*'):lower() == o.name then
                            local buf = ffi.new('uint8_t[?]', size)
                            ffi.copy(buf, s:sub(at, at + size - 1), size)
                            ffi.cast(U16P, buf + 30)[0] = o.id
                            call('uint8_t(__cdecl*)(void*, uint32_t, int)', 0x538440)(buf, size, 0)
                            return
                        end
                        at = at + size
                    end
                end
            end
        end
    end
end

function Apply.mapRoom(a)
    local pool, n = word(word(a)[0]), 0
    for i = 0, pool[2] - 1 do if ptr(pool[1])[i] >= 128 then n = n + 1 end end
    return n
end

function Apply.mapPlace(touched)  -- после ответа ModLoader: поставить своё; ответ: файлы, с которыми справились
    local done = {}
    if not Apply.engine() then return done end
    for file, plan in pairs(Apply.mapTouched(touched)) do
        if plan.ok then
            local found, parked, new, back, ok = Apply.mapFind(plan.want), Apply.mapParked(), {}, {}, true
            for _, o in ipairs(plan.want) do
                if not found[o] then new[#new + 1] = o elseif parked[found[o].at] then back[found[o].at] = true end
                local info = word(MODELS)[o.id]
                if info == 0 or u32(ptr(info), 4) ~= Apply.nameKey(o.name) then ok = false  -- модель появится только при запуске
                else
                    if u32(ptr(info), 0x14) == 0 then Apply.mapCol(o) end
                    if u32(ptr(info), 0x14) == 0 then ok = false end
                end
            end
            if #new > 1000 or Apply.mapRoom(BUILDINGS) < #new + 200 or Apply.mapRoom(DUMMIES) < #new + 100 then ok = false end
            if ok then
                for a in pairs(back) do call('void(__cdecl*)(uint32_t)', 0x563220)(a); parked[a] = nil end
                Apply.mapParked(parked)
                local list, count, n = word(0xBCC0E0), word(0xBCC0D8), 0
                local make = call('uint32_t(__cdecl*)(const char*)', 0x538690)
                for _, o in ipairs(new) do
                    local e = make(o.line)
                    if e ~= 0 then word(e + 0x30)[0] = 0xFFFFFFFF; list[n] = e; n = n + 1 end
                end
                if n > 0 then
                    count[0] = n
                    call('void(__cdecl*)(int, int, int)', 0x5B51E0)(0, 0, 0)  -- дальность, большие здания и добавление в мир
                    count[0] = 0
                end
                done[file] = true
                if n > 0 or next(back) then log(file .. ': ' .. u8:decode('новых объектов на карте: ') .. n .. u8:decode(', возвращено: ') .. (function() local c = 0; for _ in pairs(back) do c = c + 1 end; return c end)()) end
            end
        end
    end
    return done
end
if jit then jit.off(Apply.mapPark); jit.off(Apply.mapPlace); jit.off(Apply.mapCol) end

------------------------------------------------------------------------ моды на оружие только у себя
-- ModLoader подменяет модель сразу всем, но в руках у каждого человека лежит своя копия модели. Поэтому стандартное
-- оружие читаем из архивов игры сами, даём игре подготовить его как обычно и вкладываем его копию в руки остальным.
local Own = { ready = {} }
local PEDS, ME, FRAMEINFO = 0xB74490, 0xB6F5F0, 0x8D6090

function Own.engine()
    if Own.ok ~= nil then return Own.ok end
    Own.ok = false
    if not Apply.engine() then return false end
    for a, hex in pairs({
        [0x7ECEF0] = 'A1 24 7B C9 00', [0x7ECE20] = '83 EC 08 56 8B 74 24 10', [0x7ED2D0] = '83 EC 0C 8D 44 24 04', [0x74B420] = '83 EC 44 8D 44 24 04',
        [0x731DD0] = 'A1 0C 80 C8 00 8B 48 04', [0x749F70] = '83 EC 14 53 55 56 57', [0x74A310] = '53 55 56 8B 74 24 10', [0x733750] = '8B 0D 90 60 8D 00 56',
        [0x4C5400] = '83 EC 08 8B 44 24 10', [0x4C9910] = '56 8B 74 24 08 56 E8', [0x4C5140] = '56 8B F1 8B 46 1C',
        [0x5E3990] = '53 56 8B F1 8B 86 98 05', [0x7C7550] = '8B 44 24 04 8B 0D A8 78 C9 00',
        [0x749B70] = '8B 44 24 04 53 55 56 57 8D 78 08', [0x734B90] = '56 57 8B 7C 24 0C 8B 47 18',
    }) do if not Apply.same(ptr(a), hex) then return false end end
    Own.ok = true
    return true
end

function Own.models()  -- номер оружия -> имя, только для оружия, которое сейчас подменяет какой-нибудь мод
    if not Mods.seen then INI.load(); Mods.scan() end
    if Own.list and Own.rev == Mods.rev then return Own.list end
    Own.list, Own.rev = {}, Mods.rev
    for base, kind in pairs(DB.kind) do
        local id, txd = DB.id[base], DB.txd[base]
        if kind == 'weap' and id and id < 20000 and txd and (Apply.winner(base .. '.dff') or Apply.winner(txd .. '.txd')) then Own.list[id] = base end
    end
    return Own.list
end

function Own.stream(file, use)  -- отдать файл из архива игры её же чтению
    local src = DB.find(file)
    if not src then return end
    local f, buf = File.open(src), alloc(src.size)
    local ok, r = pcall(function()
        if not f:read(0, src.size, buf) then return end
        local mem = ffi.new('uint32_t[2]', tonumber(ffi.cast('uint32_t', buf)), src.size)
        local s = call('uint32_t(__cdecl*)(int, int, void*)', 0x7ECEF0)(3, 1, mem)  -- RwStreamOpen: память, чтение
        if s == 0 then return end
        local r = use(s)
        call('int(__cdecl*)(uint32_t, void*)', 0x7ECE20)(s, nil)
        return r
    end)
    f:close()
    free(buf)
    if not ok then error(r, 0) end
    return r
end

local function geometry(clump)  -- первая деталь модели
    local link = word(clump + 8)[0]
    return link ~= clump + 8 and word(link - 0x40 + 0x18)[0] or 0
end

local function has(clump, geom)  -- порядок деталей у копии другой, поэтому смотрим все
    local link = word(clump + 8)[0]
    while link ~= clump + 8 do
        if word(link - 0x40 + 0x18)[0] == geom then return true end
        link = word(link)[0]
    end
    return false
end

function Own.load(id, base)  -- стандартная модель, подготовленная самой игрой
    local info = word(MODELS)[id]
    if info == 0 or word(word(info)[0])[16] ~= 0x4C9910 or bit.band(ptr(info)[0x13], 3) ~= 0 then return end  -- не оружие или с анимацией
    Own.slots = (Own.slots or 0) + 1
    local slot = call('int(__cdecl*)(const char*)', 0x731C80)('mmown' .. Own.slots)
    if not Own.stream(DB.txd[base] .. '.txd', function(s) return call('uint8_t(__cdecl*)(int, uint32_t)', 0x731DD0)(slot, s) ~= 0 end) then return end
    call('void(__cdecl*)(int)', 0x731A00)(slot)
    call('void(__cdecl*)()', 0x7316A0)()
    call('void(__cdecl*)(int)', 0x7319C0)(slot)
    local ok, clump = pcall(Own.stream, base .. '.dff', function(s)
        if call('int(__cdecl*)(uint32_t, uint32_t, void*, void*)', 0x7ED2D0)(s, 0x10, nil, nil) == 0 then return 0 end
        return call('uint32_t(__cdecl*)(uint32_t)', 0x74B420)(s)
    end)
    call('void(__cdecl*)()', 0x7316B0)()
    if not ok or not clump or clump == 0 or geometry(clump) == 0 then return end
    -- описание модели у игры одно, поэтому готовим на его копии, чтобы не задеть модель мода
    local fake = ffi.new('uint8_t[64]')
    ffi.copy(fake, ptr(info), 0x28)
    ffi.cast(U16P, fake + 0xA)[0] = slot
    ffi.cast(U32P, fake + 0x1C)[0], ffi.cast(I32P, fake + 0x20)[0] = 0, -1
    call('void(__thiscall*)(void*, uint32_t)', 0x4C9910)(fake, clump)  -- CWeaponModelInfo::SetClump
    return { clump = clump, geometry = geometry(clump), fake = fake }
end

function Own.give(ped, new, info)  -- вложить модель в руки вместо прежней
    local old = word(ped + 0x4F4)[0]
    call('void(__cdecl*)(uint32_t, uint32_t)', 0x733750)(new, info)  -- иначе игра не узнает своё оружие и не уберёт его
    word(ped + 0x4F4)[0] = new
    word(ped + 0x4F8)[0] = call('uint32_t(__cdecl*)(uint32_t, const char*)', 0x4C5400)(new, 'gunflash')
    if call('uint32_t(__cdecl*)(uint32_t)', 0x7C7550)(geometry(old)) ~= 0 then
        call('void(__cdecl*)(uint32_t, uint32_t, uint32_t)', 0x749B70)(old, 0x734B90, 0)
    end
    call('int(__cdecl*)(uint32_t)', 0x74A310)(old)
end

function Own.each(use)  -- все, кроме себя, у кого в руках модель
    local pool, me = word(PEDS)[0], word(ME)[0]
    if pool == 0 or me == 0 then return end
    local at, flags, n = word(pool)[0], ptr(word(pool)[1]), word(pool)[2]
    for i = 0, n - 1 do
        local ped = at + i * 0x7C4
        if flags[i] < 128 and ped ~= me then
            local clump, id = word(ped + 0x4F4)[0], i32(ped + 0x740)
            if clump ~= 0 and id > 0 and id < 20000 then
                local info = word(MODELS)[id]
                if info ~= 0 and geometry(clump) ~= 0 and word(word(clump + 4)[0] + word(FRAMEINFO)[0])[0] == info then use(ped, id, info, clump) end
            end
        end
    end
end

function Own.back()  -- вернуть всем то, что поставил ModLoader
    if not next(Own.ready) then return end
    Own.each(function(ped, id, info, clump)
        local t = Own.ready[id]
        if t and has(clump, t.geometry) and word(info + 0x1C)[0] ~= 0 then
            local new = call('uint32_t(__thiscall*)(uint32_t)', word(word(info)[0])[11])(info)  -- CreateInstance
            if new ~= 0 then Own.give(ped, new, info) end
        end
    end)
end

function Own.step()  -- раз в кадр из main
    if Own.dead or Apply.wait then return end
    if not cfg.mine then
        if Own.used then Own.used = nil; Own.back() end
        return
    end
    if not Own.engine() then
        Own.dead = true
        log(u8:decode('моды только у себя: другая версия игры, не работает'))
        return
    end
    Own.used = true
    local list, loaded = Own.models(), false
    Own.each(function(ped, id, info, clump)
        local base = list[id]
        if not base then return end
        local t = Own.ready[id]
        if t == nil then
            if loaded then return end  -- не больше одной загрузки за кадр
            loaded = true
            local ok, r = pcall(Own.load, id, base)
            t = ok and r or false
            Own.ready[id] = t
            log(base .. ': ' .. u8:decode(t and 'у остальных стандартная модель' or 'стандартную модель взять не удалось') .. (ok and '' or ' ' .. tostring(r)))
        end
        if t and not has(clump, t.geometry) then
            local new = call('uint32_t(__cdecl*)(uint32_t)', 0x749F70)(t.clump)
            if new ~= 0 then Own.give(ped, new, info) end
        end
    end)
end

function Own.safe(f)
    local ok, e = pcall(f)
    if not ok then Own.dead = true; log('own: ' .. tostring(e)) end
end
if jit then for _, f in ipairs({ Own.load, Own.stream, Own.give, Own.each, Own.back, Own.step }) do jit.off(f, true) end end

-- particle.txd: тени, дым, капли, короны. Игра запоминает адреса этих текстур при запуске, поэтому сами текстуры
-- не трогаем, а меняем картинку внутри них. Прежние картинки остаются в памяти и нужны, чтобы вернуться назад.
local function texEach(dict, use)
    local link = word(dict + 8)[0]
    while link ~= dict + 8 do
        local after = word(link)[0]
        use(link - 8, cstr(ptr(link + 8), 32):lower())
        link = after
    end
end

function Apply.txdDict(slot) return slot >= 0 and word(word(word(0xC8800C)[0])[0] + slot * 12)[0] or 0 end

function Apply.ptLoad(path)  -- имя -> картинка
    if not Apply.txdFine(path) then return end
    Apply.ptSlots = (Apply.ptSlots or 0) + 1
    local slot = call('int(__cdecl*)(const char*)', 0x731C80)('mmpt' .. Apply.ptSlots)
    if call('uint8_t(__cdecl*)(int, const char*)', 0x7320B0)(slot, path) == 0 then return end
    call('void(__cdecl*)(int)', 0x731A00)(slot)
    local dict, set = Apply.txdDict(slot), {}
    if dict == 0 then return end
    texEach(dict, function(tex, name)
        if word(tex)[0] ~= 0 then set[name] = word(tex)[0]; word(tex)[0] = 0 end  -- у картинки должен быть один хозяин
    end)
    return next(set) and set
end

-- Файлы, которые ModLoader ставит только при запуске игры (no_reinstall): имя в памяти игры, где лежит обычный, наша пометка
Apply.packs = {
    ['particle.txd'] = { 'particle', '\\models\\particle.txd', 'ModMenuPt' },
    ['vehicle.txd'] = { 'vehicle', '\\models\\generic\\vehicle.txd', 'ModMenuVt' },  -- фары, стёкла, грязь на машинах
    ['plant1.txd'] = { 'grass_pc', '\\models\\grass\\plant1.txd', 'ModMenuGt' },     -- трава
}

function Apply.wanted(file, stock, mark)  -- что должно стоять и что стоит сейчас: путь, ключ, прежний ключ
    local f = Apply.winner(file)
    local path = f and f.path or stock
    local key, was = fileKey(path), Apply.keep(mark)
    if not was then
        local b = Apply.booted(file)
        was = b and fileKey(b ~= '' and b or stock) or '?'
    end
    return path, key, was
end

function Apply.ptSync(file)  -- true: картинки в игре соответствуют включённым модам
    file = file or 'particle.txd'
    local pack = Apply.packs[file]
    if not Apply.engine() or not Apply.same(ptr(0x731850), '8B 44 24 04 53 55 56 57') then return false end
    local dict = Apply.txdDict(call('int(__cdecl*)(const char*)', 0x731850)(pack[1]))
    if dict == 0 then return false end
    local stock = GAME .. pack[2]
    local path, key, was = Apply.wanted(file, stock, pack[3])
    if not key then return false end
    if key == was then return true end
    Apply.ptSets = Apply.ptSets or {}
    local sets = Apply.ptSets[file] or {}
    Apply.ptSets[file] = sets
    local set = sets[key] or Apply.ptLoad(path)
    if not set then return false end
    if path ~= stock then  -- чего в моде нет, берём из файла игры
        local rest
        texEach(dict, function(_, name)
            if not set[name] and rest == nil then rest = Apply.ptLoad(stock) or false end
            if not set[name] and rest then set[name] = rest[name] end
        end)
    end
    local old = {}
    texEach(dict, function(tex, name)
        old[name] = word(tex)[0]
        if set[name] then word(tex)[0] = set[name] end
    end)
    sets[was], sets[key] = old, nil
    Apply.keep(pack[3], key)
    return true
end

-- Модели травы: повторяем то, что игра делает с ними при запуске (0x5DD220), но с файлом мода. Прежние остаются в памяти.
function Apply.grassLoad(path)
    if not Apply.dffFine(path) then return end
    local stream = call('uint32_t(__cdecl*)(int, int, const char*)', 0x7ECEF0)(2, 1, path)
    if stream == 0 then return end
    local clump = 0
    if call('int(__cdecl*)(uint32_t, uint32_t, void*, void*)', 0x7ED2D0)(stream, 16, nil, nil) ~= 0 then
        clump = call('uint32_t(__cdecl*)(uint32_t)', 0x74B420)(stream)
    end
    call('int(__cdecl*)(uint32_t, void*)', 0x7ECE20)(stream, nil)
    if clump == 0 then return end
    local atomic = call('uint32_t(__cdecl*)(uint32_t)', 0x734820)(clump)
    if atomic == 0 then call('int(__cdecl*)(uint32_t)', 0x74A310)(clump); return end
    local mode = call('void(__cdecl*)(uint32_t, int)', 0x734D80)
    mode(atomic, 4)
    call('uint32_t(__cdecl*)(uint32_t)', 0x5DD100)(atomic)
    local geo = word(atomic + 0x18)[0]
    call('uint32_t(__cdecl*)(uint32_t, int)', 0x74C7D0)(geo, 0xFFF)
    word(geo + 8)[0] = bit.bor(bit.band(word(geo + 8)[0], bit.bnot(0x30)), 0x40)
    local white = word(geo + 0x30)[0]
    if bit.band(word(geo + 8)[0], 8) ~= 0 and white ~= 0 then ffi.fill(ptr(white), i32(geo + 0x14) * 4, 255) end
    call('uint32_t(__cdecl*)(uint32_t)', 0x74C800)(geo)
    call('uint32_t(__cdecl*)(uint32_t, void*, void*)', 0x74C790)(geo, ffi.cast('void*', 0x5DD0B0), ffi.new('uint32_t[1]', 0x32000000))
    local own = call('uint32_t(__cdecl*)(uint32_t)', 0x749E60)(atomic)
    call('int(__cdecl*)(uint32_t)', 0x74A310)(clump)
    if own == 0 then return end
    mode(own, 2)
    call('void(__cdecl*)(uint32_t, uint32_t)', 0x74BF20)(own, call('uint32_t(__cdecl*)()', 0x7F0410)())
    return own
end

function Apply.grassSync(file)  -- 'grass0_1.dff' .. 'grass1_4.dff'
    local a, b = file:match('^grass([01])_([1-4])%.dff$')
    if not a or not Apply.engine() then return false end
    for p, hex in pairs({
        [0x7ECEF0] = 'A1 24 7B C9 00 8B 0D 2C', [0x7ED2D0] = '83 EC 0C 8D 44 24 04 8D', [0x74B420] = '83 EC 44 8D 44 24 04 8D', [0x7ECE20] = '83 EC 08 56 8B 74 24 10',
        [0x734820] = '51 8B 4C 24 08 8D 44 24', [0x734D80] = '8B 44 24 08 8B 4C 24 04', [0x5DD100] = '8B 44 24 04 83 EC 0C 53', [0x74C7D0] = '8B 44 24 08 56 8B 74 24',
        [0x74C800] = '83 EC 24 53 8B 5C 24 2C', [0x74C790] = '53 55 56 57 8B 7C 24 14', [0x749E60] = '53 E8 EA FD FF FF 8B D8', [0x74A310] = '53 55 56 8B 74 24 10 57',
        [0x7F0410] = 'A1 24 7B C9 00 8B 0D 6C', [0x74BF20] = '8B 44 24 08 56 8B 74 24', [0x5DD0B0] = '8B 15 74 91 C0 00 8B 44',
    }) do if not Apply.same(ptr(p), hex) then return false end end
    local slot = word(0xC039F0 + a * 16 + (b - 1) * 4)
    if slot[0] == 0 or word(0xC09174)[0] == 0 then return false end
    local mark = 'ModMenuGr' .. a .. b
    local path, key, was = Apply.wanted(file, GAME .. '\\models\\grass\\' .. file, mark)
    if not key then return false end
    if key == was then return true end
    Apply.grass = Apply.grass or {}
    local sets = Apply.grass[file] or {}
    Apply.grass[file] = sets
    local new = sets[key] or Apply.grassLoad(path)
    if not new then return false end
    sets[was], sets[key], slot[0] = slot[0], nil, new
    Apply.keep(mark, key)
    return true
end

-- procobj.dat (мелкие предметы на земле). ModLoader принимает новый файл, но игре о нём не сообщает.
-- Делаем то же, что сама игра при новой игре: убрать расставленное и прочитать файл заново.
function Apply.procSync()
    if not Apply.engine() or (lfs.currentdir() or ''):lower():gsub('\\+$', '') ~= GAME:lower() then return false end
    if not Apply.same(ptr(0x5A3EA0), '53 55 56 57 8B F9 8D AF') or not Apply.same(ptr(0x5A3EE0), '53 8B D9 8B 43 04 56 33') then return false end
    call('void(__thiscall*)(uint32_t)', 0x5A3EE0)(0xBB7CB0)
    call('uint8_t(__thiscall*)(uint32_t)', 0x5A3EA0)(0xBB7CB0)
    return i32(0xBB7CB4) > 0
end

-- ped.ifp: ходьба, бег, удары, стойки. Этот набор всегда занят, выгрузить его нельзя, поэтому ничего не удаляем.
-- Новый файл игра читает под временным именем, а потом мы меняем содержимое записей об анимациях: адреса записей прежние.
-- Кто сейчас идёт или бьёт, доигрывает старые кадры (они остаются в памяти), следующая анимация уже новая.
function Apply.boneKey(seq)
    return bit.band(ptr(seq)[4], 16) ~= 0 and word(seq)[0] % 65536 or 'n' .. word(seq)[0]
end

function Apply.pedLinks(first, count)  -- какая часть тела какой анимацией управляет: списки игры, номера частей
    local lo, hi, links, bones = HIERS + first * 24, HIERS + (first + count) * 24, {}, {}
    local groups = i32(0xB4EA34)
    if groups == 0 then return end
    for g = 0, i32(0xB4EA28) - 1 do
        local group = groups + g * 20
        local anims, model = i32(group + 4), i32(0x8AA5A8 + g * 0x30 + 0x20)
        for i = 0, (anims ~= 0 and i32(group + 8) or 0) - 1 do
            local a = anims + i * 20
            local hier, seqs, nodes = i32(a + 0x10), i32(a + 0xC), ffi.cast('uint16_t*', a + 4)[0]
            if hier >= lo and hier < hi and seqs ~= 0 and nodes > 0 then
                local id = model .. '*' .. nodes
                links[#links + 1] = { hier = hier, seqs = seqs, nodes = nodes, id = id }
                bones[id] = bones[id] or {}
                for n = 0, nodes - 1 do
                    local s = i32(seqs + n * 4)
                    if s ~= 0 then bones[id][Apply.boneKey(s)] = n end
                end
            end
        end
    end
    return links, bones
end

function Apply.pedBind(link, bones)  -- список частей тела по нынешнему содержимому записи, так же, как его составляет игра
    local list, seqs = {}, i32(link.hier + 4)
    for i = 0, ffi.cast('uint16_t*', link.hier + 8)[0] - 1 do
        local s = seqs + i * 12
        local n = ffi.cast('uint16_t*', s + 6)[0] > 0 and bones[link.id][Apply.boneKey(s)]
        if n then list[n] = s end
    end
    return list
end

function Apply.pedLoad(path, index, first, count)  -- номер анимации -> новое содержимое её записи
    local size = lfs.attributes(path, 'size')
    local src = size and { path = path, base = 0, size = size }
    local inner, _, n
    if src then inner, _, n = Apply.animNames(src) end
    local blocks, anims = i32(0xB4EA30), i32(0xB4EA2C)
    if not inner or n < 1 or anims + n > MAXANIMS or blocks >= 180 then return end
    local f = File.open(src)
    if not f then return end
    local b = alloc(size)
    local spare, slot = HIERS + anims * 24, BLOCKS + blocks * 32
    local before, slotBefore = ffi.string(ptr(spare), n * 24), ffi.string(ptr(slot), 32)
    local out
    local ok, e = pcall(function()
        if not f:read(0, size, b) then return end
        ffi.fill(b + 8, 24)
        ffi.copy(b + 8, 'mm_ped_new')
        local mem = ffi.new('uint32_t[2]', tonumber(ffi.cast('uint32_t', b)), size)
        local stream = call('uint32_t(__cdecl*)(int, int, void*)', 0x7ECEF0)(3, 1, mem)
        if stream == 0 then return end
        call('void(__cdecl*)(uint32_t, int, void*)', 0x4D47F0)(stream, 1, nil)
        call('int(__cdecl*)(uint32_t, void*)', 0x7ECE20)(stream, nil)
        if i32(0xB4EA30) ~= blocks + 1 or i32(slot + 0x14) ~= anims or i32(slot + 0x18) ~= n then return end
        local byHash = {}
        for i = 0, n - 1 do
            local h = spare + i * 24
            if ptr(h)[0xA] ~= 0 and ffi.cast('uint16_t*', h + 8)[0] > 0 then
                -- длительность игра считает при первой распаковке, а нам она нужна сразу: ноль остановил бы тех, кто сейчас идёт
                call('void(__thiscall*)(uint32_t)', 0x4CF5F0)(h)
                call('void(__thiscall*)(uint32_t)', 0x4CF760)(h)
                ptr(h)[0xA] = 1
            end
            word(h + 0xC)[0], word(h + 0x14)[0] = index, 0
            local hash = word(h)[0]
            if not byHash[hash] and ffi.cast('uint16_t*', h + 8)[0] > 0 then byHash[hash] = ffi.string(ptr(h), 24) end
        end
        out = {}
        for i = 0, count - 1 do out[i] = byHash[word(HIERS + (first + i) * 24)[0]] end
    end)
    ffi.cast('int32_t*', 0xB4EA30)[0], ffi.cast('int32_t*', 0xB4EA2C)[0] = blocks, anims
    ffi.copy(ptr(spare), before, n * 24)
    ffi.copy(ptr(slot), slotBefore, 32)
    f:close()
    free(b)
    if not ok then error(e, 0) end
    return out and next(out) and out
end

function Apply.pedSync()  -- true: анимации персонажей соответствуют включённым модам
    if not Apply.animGame() or not Apply.engine() then return false end
    for a, hex in pairs({
        [0x7ECEF0] = 'A1 24 7B C9 00 8B 0D 2C', [0x7ECE20] = '83 EC 08 56 8B 74 24 10',
        [0x4D42A0] = '8B 4C 24 04 8B 41 14 85', [0x4CF5F0] = '51 53 55 56 57 33 FF 57', [0x4CF760] = '51 53 55 56 6A 01 8B F1',
    }) do if not Apply.same(ptr(a), hex) then return false end end
    local index = Apply.animBlock('ped')
    if not index or ptr(BLOCKS + index * 32)[0x10] == 0 then return false end
    local first, count = i32(BLOCKS + index * 32 + 0x14), i32(BLOCKS + index * 32 + 0x18)
    local stock = GAME .. '\\anim\\ped.ifp'
    local path, key, was = Apply.wanted('ped.ifp', stock, 'ModMenuPed')
    if not key then return false end
    if key == was then return true end
    local links, bones = Apply.pedLinks(first, count)
    if not links or #links == 0 then return false end
    for _, l in ipairs(links) do  -- понимаем ли мы списки игры: наш способ обязан дать ровно то, что в них лежит
        local list = Apply.pedBind(l, bones)
        for n = 0, l.nodes - 1 do if (list[n] or 0) ~= i32(l.seqs + n * 4) then return false end end
    end
    Apply.pedSets = Apply.pedSets or {}
    local sets = Apply.pedSets
    local set = sets[key] or Apply.pedLoad(path, index, first, count)
    if not set then return false end
    local rest
    for i = 0, count - 1 do  -- чего в моде нет, берём из файла игры
        if not set[i] and path ~= stock then
            if rest == nil then rest = Apply.pedLoad(stock, index, first, count) or false end
            set[i] = rest and rest[i] or nil
        end
    end
    local old = {}
    for i = 0, count - 1 do
        local h = HIERS + (first + i) * 24
        call('void(__cdecl*)(uint32_t)', 0x4D42A0)(h)  -- вынуть из очереди на сжатие: старые кадры ещё могут проигрываться
        word(h + 0x14)[0] = 0
        old[i] = ffi.string(ptr(h), 24)
        if set[i] then ffi.copy(ptr(h), set[i], 24) end
    end
    for _, l in ipairs(links) do
        local list = Apply.pedBind(l, bones)
        for n = 0, l.nodes - 1 do ffi.cast('int32_t*', l.seqs + n * 4)[0] = list[n] or 0 end
    end
    sets[was], sets[key] = old, nil
    Apply.keep('ModMenuPed', key)
    return true
end
if jit then
    for _, f in ipairs({ Apply.ptSync, Apply.grassLoad, Apply.grassSync, Apply.procSync, Apply.boneKey, Apply.pedLinks, Apply.pedBind, Apply.pedLoad, Apply.pedSync }) do jit.off(f, true) end
end

function Apply.stale(file)  -- стоит ли сейчас не то, что было при запуске игры
    Apply.boots = Apply.boots or {}
    if Apply.boots[file] == nil then Apply.boots[file] = Apply.booted(file) or false end
    local f = Apply.winner(file)
    return not Apply.boots[file] or Apply.boots[file]:lower() ~= (f and f.path:lower() or '')
end

-- Скрипты CLEO. Запускаем той же командой 0A92, которой скрипты запускают друг друга, а вместо выгрузки ставим на паузу:
-- выгруженный посреди работы скрипт мог бы бросить свои предметы и ссылки. Нужный узнаём по его коду в памяти.
local SCRIPTS, NEVER = 0xA8B42C, 0xFFFFFFF0

function Apply.cleo()  -- CLEO 4.1.1.30f и нетронутая команда игры
    if Apply.cleoOk ~= nil then return Apply.cleoOk end
    Apply.cleoOk = false
    if not Apply.engine() then return false end
    local base = tonumber(ffi.cast('uint32_t', C.mm_GetModule('CLEO.asi')))
    if base == 0 then return false end
    if u32(ptr(base), i32(base + 0x3C) + 8) ~= 0x4D9038D9 or not Apply.same(ptr(0x469EB0), '66 FF 05 F4 47 A4 00 8B 51 14') then return false end
    if word(0x8A6168)[27] ~= base + 0x26FA or word(base + 0x1F6D8)[0xA92] ~= base + 0x49A6 then return false end
    Apply.cleoOk = true
    return true
end

function Apply.cleoFind(path)  -- работающий скрипт из этого файла
    local f = io.open(path, 'rb')
    local s = f and f:read(512) or ''
    if f then f:close() end
    if #s < 16 then return end
    local at, n = word(SCRIPTS)[0], 0
    while at ~= 0 and n < 200 do
        local code = word(at + 0x10)[0]
        if code ~= 0 then  -- у скриптов самой игры здесь 0
            local p, same = ptr(code), 0
            for i = 1, #s do
                if p[i - 1] == s:byte(i) then same = same + 1 elseif i - same > #s * 0.1 + 1 then break end
            end
            if same >= #s * 0.9 then return at end
        end
        at, n = word(at)[0], n + 1
    end
end

function Apply.cleoRun(path)
    local rel = '..\\' .. path:sub(#GAME + 2)  -- CLEO ищет от своей папки cleo
    if #rel > 98 then return false end
    local text = string.char(0x92, 0x0A, 0x0E, #rel) .. rel .. '\0\0\0'  -- команда, имя, конец параметров
    local code, script = ffi.new('uint8_t[256]'), ffi.new('uint8_t[1024]')
    ffi.copy(code, text, #text)
    ffi.cast(U32P, script + 0x14)[0] = tonumber(ffi.cast('uint32_t', code))
    call('char(__thiscall*)(void*)', 0x469EB0)(script)
    return Apply.cleoFind(path) ~= nil
end

function Apply.cleoFiles(m, use)
    for _, f in ipairs(m.files) do
        if CODE[f.ext] == 2 then use(f, m.on and f.ext == 'cs' and Apply.winner(f.base .. '.cs') == f) end
    end
end

function Apply.cleoStop(touched)  -- до ответа ModLoader: скрипт не должен просить модели, которых уже нет
    if not Apply.cleo() then return end
    for _, m in ipairs(touched) do
        Apply.cleoFiles(m, function(f, want)
            local at = f.ext == 'cs' and not want and Apply.cleoFind(f.path)
            if at then word(at + 0xCC)[0] = NEVER; log(f.name .. ': ' .. u8:decode('скрипт остановлен')) end
        end)
    end
end

function Apply.cleoStart(m)  -- true: со всеми скриптами мода справились
    if not Apply.cleo() then return false end
    local ok = true
    Apply.cleoFiles(m, function(f, want)
        if f.ext ~= 'cs' then ok = false
        elseif want then
            local at = Apply.cleoFind(f.path)
            if at then
                if word(at + 0xCC)[0] == NEVER then word(at + 0xCC)[0] = 0; log(f.name .. ': ' .. u8:decode('скрипт продолжен')) end
            else
                local run = Apply.cleoRun(f.path)
                log(f.name .. ': ' .. u8:decode(run and 'скрипт запущен' or 'скрипт не запустился'))
                ok = ok and run
            end
        end
    end)
    return ok
end
if jit then for _, f in ipairs({ Apply.ptLoad, Apply.ptSync, Apply.cleoRun, Apply.cleoStart, Apply.cleoStop, Apply.cleoFind }) do jit.off(f, true) end end

-- Картинка с диска -> точки. Читает сама Windows (WIC): png, jpg, bmp, а если в системе есть кодек, то и webp.
for _, d in ipairs({
    'int __stdcall mm_CoInit(void*, uint32_t) __asm__("CoInitializeEx");',
    'int __stdcall mm_CoCreate(const void*, void*, uint32_t, const void*, void**) __asm__("CoCreateInstance");',
    'int __stdcall mm_ToWide(uint32_t, uint32_t, const char*, int, wchar_t*, int) __asm__("MultiByteToWideChar");',
}) do pcall(ffi.cdef, d) end

local function guid(a, b, c, ...)
    local g = ffi.new('uint8_t[16]')
    ffi.cast(U32P, g)[0] = a
    ffi.cast(U16P, g + 4)[0], ffi.cast(U16P, g + 6)[0] = b, c
    for i, v in ipairs({ ... }) do g[7 + i] = v end
    return g
end

function Pic.wic()
    if Pic.factory then return Pic.factory end
    Pic.ole = Pic.ole or ffi.load('ole32')
    Pic.ole.mm_CoInit(nil, 2)  -- если игра уже включила COM по-своему, ответ с ошибкой не мешает
    local out = ffi.new('void*[1]')
    local hr = Pic.ole.mm_CoCreate(guid(0xCACAF262, 0x9370, 0x4615, 0xA1, 0x3B, 0x9F, 0x55, 0x39, 0xDA, 0x4C, 0x0A), nil, 1,
        guid(0xEC5EC8A9, 0xC395, 0x4314, 0x9C, 0x77, 0x54, 0xD7, 0xA9, 0x35, 0xFF, 0x70), out)
    if hr < 0 or out[0] == nil then error(L'Windows не дала читать картинки', 0) end
    Pic.factory = out[0]
    return Pic.factory
end

-- Точки BGRA; картинка вписана в середину прозрачного квадрата со стороной не больше limit.
-- stretch: растянуть на весь квадрат, как игра делает с прицелом, иначе его четверти не сойдутся в центре
function Pic.pixels(path, limit, stretch)
    local held, out = {}, ffi.new('void*[1]')
    local function run(o, i, sig, why, ...)
        local hr = call(sig, tonumber(ffi.cast('uint32_t', ffi.cast(PPP, o)[0][i])))(o, ...)
        if hr < 0 then error(why, 0) end
    end
    local function got() local o = out[0]; held[#held + 1] = o; return o end
    local W32 = 'int(__stdcall*)(void*, uint32_t*, uint32_t*)'
    local function convert(fac, src, last)
        run(fac, 10, 'int(__stdcall*)(void*, void**)', L'формат', out)
        local conv = got()
        run(conv, 8, 'int(__stdcall*)(void*, void*, const void*, int, void*, double, int)', L'формат картинки не подходит', src,
            guid(0x6FDDC324, 0x4E03, 0x4BFE, 0xB1, 0x85, 0x3D, 0x77, 0x76, 0x8D, 0xC9, last), 0, nil, 0, 0)
        return conv
    end
    local ok, buf, S, iw, ih = pcall(function()
        local fac, wide = Pic.wic(), ffi.new('wchar_t[520]')
        if C.mm_ToWide(0, 0, path, -1, wide, 520) == 0 then error(L'слишком длинный путь', 0) end
        run(fac, 3, 'int(__stdcall*)(void*, const wchar_t*, const void*, uint32_t, int, void**)',
            path:lower():find('%.webp$') and L'Windows не умеет открывать webp, пересохрани в png' or L'картинка не читается', wide, nil, 0x80000000, 0, out)
        run(got(), 13, 'int(__stdcall*)(void*, uint32_t, void**)', L'картинка не читается', 0, out)
        local src, w, h = got(), ffi.new('uint32_t[1]'), ffi.new('uint32_t[1]')
        run(src, 3, W32, L'картинка не читается', w, h)
        local pw, ph = tonumber(w[0]), tonumber(h[0])
        if pw < 1 or ph < 1 or pw > 8192 or ph > 8192 then Pic.huge = true; error(L'размер картинки ' .. pw .. 'x' .. ph, 0) end
        local side = 16
        while side < limit and side < max(pw, ph) do side = side * 2 end
        local s = min(1, side / max(pw, ph))
        local dw, dh = max(1, floor(pw * s + 0.5)), max(1, floor(ph * s + 0.5))
        if stretch then dw, dh = side, side end
        if dw ~= pw or dh ~= ph then  -- уменьшаем с учётом прозрачности, иначе у края появится тёмная кайма
            src = convert(fac, src, 0x10)
            run(fac, 11, 'int(__stdcall*)(void*, void**)', L'размер', out)
            local scale = got()
            run(scale, 8, 'int(__stdcall*)(void*, void*, uint32_t, uint32_t, int)', L'размер', src, dw, dh, 3)
            src = scale
        end
        src = convert(fac, src, 0x0F)
        local tmp, all = ffi.new('uint8_t[?]', dw * dh * 4), ffi.new('uint8_t[?]', side * side * 4)
        run(src, 7, 'int(__stdcall*)(void*, const void*, uint32_t, uint32_t, void*)', L'картинка не читается', nil, dw * 4, dw * dh * 4, tmp)
        local x, y = floor((side - dw) / 2), floor((side - dh) / 2)
        for i = 0, dh - 1 do ffi.copy(all + ((y + i) * side + x) * 4, tmp + i * dw * 4, dw * 4) end
        return all, side, pw, ph
    end)
    for i = #held, 1, -1 do call('uint32_t(__stdcall*)(void*)', tonumber(ffi.cast('uint32_t', ffi.cast(PPP, held[i])[0][2])))(held[i]) end
    if not ok then error(buf, 0) end
    return buf, S, iw, ih
end

-- Игра хранит четверть прицела (левую верхнюю) и рисует её четыре раза с отражением. Целый прицел узнаём по тому,
-- что он совпадает со своим отражением в обе стороны.
function Pic.whole(p, S)
    local diff, all, step = 0, 0, max(1, S / 128)
    for y = 0, S - 1, step do
        for x = 0, S - 1, step do
            local a = p[(y * S + x) * 4 + 3]
            all = all + a
            diff = diff + abs(a - p[(y * S + S - 1 - x) * 4 + 3]) + abs(a - p[((S - 1 - y) * S + x) * 4 + 3])
        end
    end
    return all > 0 and diff < all * 0.5 and all < 255 * 0.9 * math.ceil(S / step) ^ 2
end

-- Фист или прицел, по самой картинке. У четверти прицела рисунок прижат к правому и нижнему краю,
-- фист стоит посередине и занимает заметно больше места. pw, ph — размер исходного файла. nil — не понять
function Pic.guess(p, S, pw, ph)
    local s = min(1, S / max(pw, ph))
    local w, h = min(S, max(1, floor(pw * s + 0.5))), min(S, max(1, floor(ph * s + 0.5)))
    local x0, y0 = floor((S - w) / 2), floor((S - h) / 2)
    local step, all, diff, n = max(1, floor(max(w, h) / 64)), 0, 0, 0
    local function a(x, y) return p[((y0 + y) * S + x0 + x) * 4 + 3] end
    for y = 0, h - 1, step do
        for x = 0, w - 1, step do
            local v = a(x, y)
            n, all = n + 1, all + v
            diff = diff + abs(v - a(w - 1 - x, y)) + abs(v - a(x, h - 1 - y))
        end
    end
    local cover = all / n / 255
    if cover > 0.9 or cover == 0 then return nil, cover, 0 end
    if diff < all * 0.5 then return cover < 0.3 and 'site' or 'fist', cover, 0 end  -- симметрична: целый прицел или рамка фиста
    local edge = 0
    for x = 0, w - 1 do edge = edge + (a(x, h - 1) - a(x, 0)) / w end
    for y = 0, h - 1 do edge = edge + (a(w - 1, y) - a(0, y)) / h end
    edge = edge / 510
    return (cover < 0.2 or edge > 0.02 and cover < 0.6) and 'site' or 'fist', cover, edge
end

function Pic.named(s)  -- подсказка в названии файла или папки
    s = u8(s)
    local low = s:lower()
    if low:find('sitem16', 1, true) or low:find('crosshair', 1, true) or s:find('прицел', 1, true) or s:find('Прицел', 1, true) then return 'site' end
    if low:find('fist', 1, true) or s:find('фист', 1, true) or s:find('Фист', 1, true) then return 'fist' end
end

function Pic.kind(f, m, p, S, pw, ph)
    return Pic.named(f.base) or Pic.guess(p, S, pw, ph) or Pic.named(m.folder) or 'fist'
end

function Pic.quarter(p, S)
    local n = S / 2
    local q = ffi.new('uint8_t[?]', n * n * 4)
    for y = 0, n - 1 do ffi.copy(q + y * n * 4, p + y * S * 4, n * 4) end
    return q, n
end

function Pic.mirror(p, S)  -- четверть -> целый прицел, каким его рисует игра
    local n = S * 2
    local q = ffi.new('uint32_t[?]', n * n)
    local a = ffi.cast('uint32_t*', p)
    for y = 0, S - 1 do
        for x = 0, S - 1 do
            local v = a[y * S + x]
            q[y * n + x], q[y * n + n - 1 - x], q[(n - 1 - y) * n + x], q[(n - 1 - y) * n + n - 1 - x] = v, v, v, v
        end
    end
    return ffi.cast('uint8_t*', q), n, q  -- q держит память, пока на неё смотрят
end

function Pic.engine()  -- фист и прицел рисует сама игра, и рисует как обычно?
    return Apply.engine() and Apply.same(ptr(0x58D983), 'B9 FC B1 BA 00 E8') and Apply.same(ptr(0x58E3A0), 'B9 00 B2 BA 00 E8')
        and Apply.same(ptr(0x727240), '56 8B F1 8B 06 85 C0') and Apply.same(ptr(0x731850), '8B 44 24 04 53 55 56 57')
end

function Pic.load(r, path)  -- картинка -> текстура игры. Загружает сама игра, из маленького временного txd
    local p, S = Pic.pixels(path, r.id == 'site' and r.max * 2 or r.max, r.id == 'site')
    if r.id == 'site' and Pic.whole(p, S) then p, S = Pic.quarter(p, S) end
    local function n32(v) return string.char(v % 256, floor(v / 256) % 256, floor(v / 65536) % 256, floor(v / 16777216) % 256) end
    local function n16(v) return string.char(v % 256, floor(v / 256) % 256) end
    local function name32(s) return s .. ('\0'):rep(32 - #s) end
    local function chunk(id, body) return n32(id) .. n32(#body) .. n32(0x1803FFFF) .. body end
    local size = S * S * 4
    local tex = n32(9) .. n32(0x3302) .. name32(r.tex) .. name32('') .. n32(0x500) .. n32(21) .. n16(S) .. n16(S)
        .. string.char(32, 1, 4, 1) .. n32(size) .. ffi.string(p, size)
    local tmp = CFGDIR .. '\\pic.tmp'
    lfs.mkdir(getWorkingDirectory() .. '\\config'); lfs.mkdir(CFGDIR)
    if not File.put(tmp, chunk(0x16, chunk(1, n16(1) .. n16(2)) .. chunk(0x15, chunk(1, tex) .. chunk(3, '')) .. chunk(3, ''))) then
        os.remove(tmp)
        error(L'не записать временный файл', 0)
    end
    local slot, n = nil, 0
    repeat  -- имя могло остаться занятым от прошлой загрузки скрипта
        n = n + 1
        Pic.slots = (Pic.slots or 0) + 1
        slot = 'mmpic' .. Pic.slots
    until call('int(__cdecl*)(const char*)', 0x731850)(slot) < 0 or n > 2000
    slot = call('int(__cdecl*)(const char*)', 0x731C80)(slot)
    local good = slot >= 0 and Apply.txdFine(tmp) and call('uint8_t(__cdecl*)(int, const char*)', 0x7320B0)(slot, tmp) ~= 0
    os.remove(tmp)
    if not good then error(L'игра не приняла картинку', 0) end
    call('void(__cdecl*)(int)', 0x731A00)(slot)
    local at
    texEach(Apply.txdDict(slot), function(t) at = at or t end)
    if not at or word(at)[0] == 0 then error(L'игра не приняла картинку', 0) end
    word(at + 0x54)[0] = 0x100000  -- игра «удаляет» свои текстуры худа, нашу она удалить не должна
    return at
end

-- У спрайта худа внутри только адрес текстуры. Меняем адрес, а сами текстуры игры не трогаем.
-- state: роль -> { наша текстура, прежняя, ключ }; лежит в памяти процесса, чтобы пережить перезагрузку скрипта
function Pic.recall()
    if Pic.state then return Pic.state end
    Pic.state = {}
    for id, ours, orig, key in (Apply.keep('ModMenuPic') or ''):gmatch('(%w+)|(%d+)|(%d+)|([^\n]*)\n') do
        Pic.state[id] = { ours = tonumber(ours), orig = tonumber(orig), key = key }
        Pic.cache[key] = tonumber(ours)
    end
    return Pic.state
end

function Pic.store()
    local s = ''
    for id, q in pairs(Pic.state) do s = s .. id .. '|' .. q.ours .. '|' .. q.orig .. '|' .. q.key .. '\n' end
    if s ~= '' or Apply.keep('ModMenuPic') then Apply.keep('ModMenuPic', s ~= '' and s or '-') end
end

function Pic.park()  -- вернуть игре её текстуры
    local st = Pic.recall()
    for _, r in ipairs(Pic.roles) do
        local q = st[r.id]
        if q then
            if word(r.at)[0] == q.ours then word(r.at)[0] = q.orig end
            st[r.id] = nil
        end
    end
    Pic.store()
end

function Pic.sync()  -- поставить то, что сейчас включено; ответ: текст ошибки или nil
    local st, bad = Pic.recall(), nil
    if not Pic.engine() then
        for _, r in ipairs(Pic.roles) do if Apply.winner(r.key) then return L'Фист и прицел не сменить: другая версия игры или их рисует другой скрипт' end end
        return
    end
    for _, r in ipairs(Pic.roles) do
        local f, m = Apply.winner(r.key)
        local q, now_ = st[r.id], word(r.at)[0]
        if q and now_ ~= q.ours then st[r.id], q = nil, nil end  -- игра перезагрузила худ: прежней текстуры больше нет
        if f and now_ == 0 then Pic.again = true  -- худ ещё не загружен
        elseif f then
            local key = (fileKey(f.path) or '?') .. '*' .. r.id
            if not q or q.key ~= key then
                local ok, tex = true, Pic.cache[key]
                if not tex then ok, tex = pcall(Pic.load, r, f.path) end
                if ok then
                    Pic.cache[key] = tex
                    st[r.id] = { ours = tex, orig = q and q.orig or now_, key = key }
                    word(r.at)[0] = tex
                    log(u8:decode(r.title .. ': ') .. f.name)
                else
                    bad = r.title .. ': ' .. tostring(tex)
                    log(u8:decode(bad))
                    f = nil
                end
            end
        end
        if not f and q then word(r.at)[0] = q.orig; st[r.id] = nil end
    end
    Pic.store()
    return bad
end

function Pic.step()  -- раз в кадр из main: первый запуск и худ, который игра загрузила заново
    if Pic.dead or Apply.wait then return end
    if not Pic.ready then
        if not INI.lines then INI.load(); Mods.scan() end
        Pic.ready = true
        Pic.again = true
    end
    if not Pic.again then
        for _, r in ipairs(Pic.roles) do
            local q, at = Pic.state and Pic.state[r.id], 0
            if q then at = word(r.at)[0] end
            if q and at ~= 0 and at ~= q.ours then Pic.again = true end
        end
    end
    if Pic.again and (Pic.next or 0) < now() then
        Pic.again, Pic.next = nil, now() + 1
        local ok, e = pcall(Pic.sync)
        if not ok then Pic.dead = true; log('pic: ' .. tostring(e)) end
    end
end

function Pic.save(m)  -- записать выбор в папку мода
    local s = ''
    for _, id in ipairs({ 'fist', 'site' }) do if m.picks[id] then s = s .. id .. ' = ' .. m.picks[id] .. '\r\n' end end
    for _, f in ipairs(m.pics) do if m.fav[f.rel] then s = s .. 'fav = ' .. f.rel .. '\r\n' end end
    local path = MLDIR .. '\\' .. m.folder .. '\\' .. Pic.note
    if not File.save(path, s) then Apply.say(L'Не удалось записать выбор в папку мода', true); return false end
    local files = {}
    for _, f in ipairs(m.files) do if f.name:lower() ~= Pic.note:lower() then files[#files + 1] = f end end
    files[#files + 1] = { path = path, size = #s, name = Pic.note, base = 'modmenu', ext = 'pic' }
    m.files = files
    return true
end
if jit then for _, f in ipairs({ Pic.pixels, Pic.mirror, Pic.wic, Pic.load, Pic.sync, Pic.park, Pic.step, Pic.recall }) do jit.off(f, true) end end

function Apply.live(touched)  -- файлы, которые сменили сами
    local list, fx, done = {}, false, {}
    for name in pairs(touched) do
        local m = Mods.byName[name]
        if m then
            list[#list + 1] = m
            fx = fx or m.set['effects.fxp'] ~= nil or m.set['effectspc.txd'] ~= nil
        end
    end
    local ok, r = pcall(Apply.mapPlace, list)
    if ok then done = r else log('map: ' .. tostring(r)) end
    if fx then
        ok, r = pcall(Apply.fxSync)
        if not ok then log('fx: ' .. tostring(r)) end
        done['effects.fxp'] = ok and r or nil
        done['effectspc.txd'] = done['effects.fxp']
        log(u8:decode(done['effects.fxp'] and 'эффекты обновлены на ходу' or 'эффекты на ходу не сменить, нужен перезапуск'))
    end
    local own = {}  -- файл -> кто его меняет
    for _, m in ipairs(list) do
        for file in pairs(m.set) do
            own[file] = Apply.packs[file] and Apply.ptSync or file:find('^grass[01]_[1-4]%.dff$') and Apply.grassSync
                or file == 'ped.ifp' and Apply.pedSync or file == 'procobj.dat' and Apply.procSync or nil
        end
    end
    for file, sync in pairs(own) do
        ok, r = pcall(sync, file)
        if not ok then log(file .. ': ' .. tostring(r)) end
        done[file] = ok and r or nil
        log(file .. ': ' .. u8:decode(done[file] and 'обновлён на ходу' or 'на ходу не сменить, нужен перезапуск'))
    end
    local okP, badP = pcall(Pic.sync)
    if not okP then log('pic: ' .. tostring(badP)) elseif badP then done.note = badP end
    done.cleo = {}
    for _, m in ipairs(list) do
        local fit = m.cleo
        for file in pairs(m.on and m.set or {}) do  -- карта не встала: скрипту не на чем работать
            if Apply.mapFiles()[file] and not done[file] then fit = false end
        end
        if fit then
            ok, r = pcall(Apply.cleoStart, m)
            if not ok then log('cleo: ' .. tostring(r)) end
            done.cleo[m.name] = ok and r or nil
        end
    end
    return done
end

function Apply.commit(touched, note)
    Apply.fixHud()
    Apply.wakeWatch()
    local from = logSize()
    local ok, same = INI.save()
    if not ok then Apply.say(L'Не удалось записать modloader.ini', true); INI.text = nil; INI.load(); Mods.refresh(); return end
    Mods.refresh()
    if same and not Apply.wait then Apply.say(note or L'Готово'); return end  -- менять нечего, ответа не будет
    Apply.touched = Apply.touched or {}
    for _, m in ipairs(touched) do Apply.touched[m.name] = true; m.restart = nil end
    if not Apply.auto then Apply.say(L'Сохранено, но AutoRefresh выключен: сработает после перезапуска игры', true); return end
    if not Apply.canLog then Apply.say(L'Отправлено в ModLoader'); return end
    local fine, err = pcall(Apply.mapPark, touched)
    if not fine then log('map: ' .. tostring(err)) end
    fine, err = pcall(Apply.cleoStop, touched)
    if not fine then log('cleo: ' .. tostring(err)) end
    for _, m in ipairs(touched) do
        if m.set['hud.txd'] and Pic.state then  -- игра сейчас перезагрузит худ: пусть удаляет своё, а не наше
            fine, err = pcall(Pic.park)
            if not fine then log('pic: ' .. tostring(err)) end
            break
        end
    end
    Apply.wait = { t = now(), from = from, note = note }
    Apply.delay(30)
    Apply.say(L'ModLoader применяет изменения...')
end

function Apply.step()  -- раз в кадр из main
    local w = Apply.wait
    if not w or now() - (w.last or 0) < 0.05 then return end
    w.last = now()
    local f = io.open(MLLOG, 'rb')
    if not f then
        Apply.wait = nil
        Apply.delay(1000)
        Apply.say(L'Настройки сохранены, но ответа ModLoader в логе нет', true)
        return
    end
    local size = logSize()
    if size < w.from then w.from = 0 end
    f:seek('set', w.from)
    local text = f:read(size - w.from) or ''  -- дальше может лежать записанное другим окном
    f:close()
    -- ModLoader обновляет моды целиком за один заход в том же потоке, что и скрипт:
    -- раз начало уже в логе, к этому моменту всё закончено
    local _, stop = text:find('Reading profile named', 1, true)
    if stop and text:find('Scanning mods at', stop, true) then
        local failed = 0
        Apply.delay(1000)
        log(string.format('ModLoader ответил через %.2f с', now() - w.t))
        local live = Apply.live(Apply.touched)
        for name, rest in text:gmatch('Failed to %a+ file "modloader\\([^\\"]+)\\([^"\r\n]+)"') do
            local m = Mods.byName[name:lower()]
            local file = rest:lower():match('[^\\]+$')
            if m and not live[file] and Apply.touched[m.name] and not m.restart and Apply.stale(file) then m.restart = true; failed = failed + 1 end
        end
        for name in pairs(Apply.touched) do  -- эти файлы ModLoader принимает без ошибки, но игра о них до перезапуска не узнает
            local m = Mods.byName[name]
            for _, file in ipairs({ 'procobj.dat', 'ped.dat', 'statdisp.dat', 'furnitur.dat' }) do
                if m and m.set[file] and not live[file] and not m.restart and Apply.stale(file) then m.restart = true; failed = failed + 1 end
            end
        end
        for name in pairs(Apply.touched) do  -- скрипты CLEO ModLoader только вычёркивает из списка: какие не удалось сменить самим, ждут перезапуска
            local m = Mods.byName[name]
            if m and m.cleo and not live.cleo[name] and not m.restart then m.restart = 'cleo'; failed = failed + 1 end
        end
        Apply.animQueue(Apply.touched)
        Apply.wait, Apply.touched, Apply.answered = nil, nil, true
        Apply.say(failed > 0 and L'Часть файлов ModLoader сменит только после перезапуска игры' or live.note or w.note or L'Готово', failed > 0 or live.note ~= nil or w.bad)
    elseif now() - w.t > 4 and not w.again then
        w.again = true
        if INI.write(INI.text) then INI.stamp = lfs.attributes(MLINI, 'modification') end
    elseif now() - w.t > 10 then
        Apply.wait = nil
        Apply.delay(1000)
        Apply.say(L'Настройки сохранены, но ответа ModLoader в логе нет', true)
    end
end

function INI.ready()  -- перед каждой правкой: свежий файл и ответ, можно ли его менять
    INI.load(); INI.state()
    if INI.error then Apply.say(INI.error, true); return false end
    return true
end

function Mods.toggle(m, on, note)
    if not INI.ready() then return end
    local bad, soft
    if on then bad, soft = Mods.broken(m) end
    if bad then Apply.say(L'Не включаю: ' .. bad, true); return end
    local err = INI.switch(m.name, on)
    if err then Apply.say(err, true); return end
    Apply.commit({ m }, note or (on and L'Включён: ' or L'Выключен: ') .. m.title .. (soft and L'. Файл ' .. soft .. L' похож на недокачанный' or ''))
end

function Mods.many(on)  -- выключить все моды или вернуть выключенные так
    if Apply.wait or Mods.job or Mods.removing then Apply.say(L'Подожди секунду: ModLoader ещё применяет прошлое изменение', true); return end
    if not INI.ready() then return end
    Mods.refresh()
    local touched, names, stuck = {}, {}, 0
    for _, m in ipairs(Mods.list) do
        local need
        if on then need = not m.on and Mods.off and Mods.off[m.name] else need = m.on end
        if need then
            local lines = {}
            for i, s in ipairs(INI.lines) do lines[i] = s end
            if on and Mods.broken(m) or INI.edit(INI.mask(m.name), m.name, on) then INI.lines = lines; stuck = stuck + 1  -- один неудачный мод не мешает остальным
            else touched[#touched + 1] = m; names[m.name] = true end
        end
    end
    local tail = stuck > 0 and L'. Не удалось: ' .. stuck or ''
    if #touched == 0 then Apply.say(stuck > 0 and L'Не получилось: мешают маски в modloader.ini или повреждённые файлы' or L'Все моды уже ' .. (on and L'включены' or L'выключены'), stuck > 0); return end
    if not on then Mods.keepOff(names) end
    Apply.commit(touched, (on and L'Включено модов: ' or L'Выключено модов: ') .. #touched .. tail)
    if on and touched[1].on then Mods.keepOff(nil) end
end

function INI.odd(m)  -- на этих знаках ModLoader обрывает имя, а масок в списке приоритетов нет
    if m.name:find('[;=]') then return L'Приоритет не задать: в имени мода есть «;» или «=». Переименуй его' end
end

-- Оставить этот мод единственным на своём месте
function Mods.solo(m)
    if not INI.ready() then return end
    Mods.refresh()
    local bad = not m.on and Mods.broken(m)
    if bad then Apply.say(L'Не включаю: ' .. bad, true); return end
    local err = INI.switch(m.name, true)
    if err then Apply.say(err, true); return end
    local touched, off, top = { m }, 0, 0
    for _, o in ipairs(Mods.list) do
        if o ~= m and o.on then
            local common, all = 0, true
            for f in pairs(o.set) do if m.set[f] then common = common + 1 else all = false end end
            if common > 0 then
                if all and not INI.switch(o.name, false) then touched[#touched + 1] = o; off = off + 1  -- меняет только то же самое
                else top = max(top, o.priority) end                                                    -- большая сборка: просто встаём выше неё
            end
        end
    end
    if top > 0 and INI.priority(m.name) <= top then
        if top >= 100 then Apply.say(L'У другого мода приоритет 100: уменьши его, иначе не перекрыть', true) end
        if INI.odd(m) then top = nil else INI.set(INI.sect('Priority'), m.name, min(100, top + 1)) end
    end
    Apply.commit(touched, top and L'Стоит: ' .. m.title .. (off > 0 and L' (выключено других: ' .. off .. ')' or '') or INI.odd(m))
end

-- Работа с файлами мода (переименовать папку, выбрать модели). Пока мод включён, игра может читать их в любую секунду,
-- поэтому порядок такой: выключить, дождаться ModLoader, поменять файлы, включить обратно.
function Mods.start(m, job)
    if Apply.wait or Mods.job or Mods.removing then Apply.say(L'Подожди секунду: ModLoader ещё применяет прошлое изменение', true); return false end
    if not INI.ready() then return false end
    Mods.refresh()
    job.name, job.on = m.name, m.on
    if m.on then
        Apply.answered = nil
        Mods.toggle(m, false, L'Применяю...')
        if m.on then return false end
        if not Apply.wait then  -- AutoRefresh или лог выключены: узнать, отпустил ли ModLoader файлы, нельзя
            m.restart = true
            Apply.say(L'Мод выключен. Перезапусти игру и повтори', true)
            return false
        end
    end
    Mods.job = job
    return true
end

function Mods.jobStep()  -- раз в кадр из main
    local job, err = Mods.job, nil
    if not job or Apply.wait then return end
    Mods.job = nil
    local m = Mods.byName[job.name]
    if not m or m.on then return end
    if job.on and not Apply.answered then err = L'ModLoader не ответил, поэтому файлы не тронуты'
    elseif m.restart == true then err = L'Файлы мода заняты игрой. Выключи его, перезапусти игру и повтори'
    else
        local ok, r = pcall(job.run, m)
        if not ok then log(job.name .. ': ' .. tostring(r)); r = L'Не получилось, подробности в moonloader.log' end
        err = r
    end
    m = Mods.byName[job.name]
    if not m then Mods.stale = true
    elseif job.solo and not err then Mods.solo(m)
    elseif job.on or job.enable and not err then
        Mods.toggle(m, true, err or job.note)
        if err and Apply.wait then Apply.wait.bad = true end
    elseif not err then Apply.commit({ m }, job.note) end
    if err then Apply.say(err, true) end
end

function Mods.move(from, to) return C.mm_MoveFile(from, to, 0) ~= 0 end

function Mods.badName(m, to)
    if to == '' then return L'Имя не может быть пустым' end
    if to:find('[\\/:*?"<>|;=%c]') then return L'В имени нельзя использовать \\ / : * ? " < > | ; = и буквы, которых нет в русском и английском' end
    if to:sub(1, 1) == '.' then return L'Имя не может начинаться с точки: такие папки ModLoader не видит' end
    if to:sub(-1) == '.' then return L'Имя не может кончаться точкой' end
    for name in lfs.dir(MLDIR) do if name ~= m.folder and name:lower() == to:lower() then return L'Папка с таким именем уже есть' end end
    for _, f in ipairs(m.files) do
        local n = #f.path - #m.folder + #to
        if n - #GAME - 1 > 255 or n > 259 then return L'Слишком длинное имя: путь к файлам мода не поместится' end
    end
end

function Mods.rename(m, to)  -- to: новое имя папки в cp1251
    if to == m.folder then return true end
    local err = Mods.badName(m, to)
    if err then Apply.say(err, true); return false end
    local job = { note = L'Переименован: ' .. show(to) }
    function job.run(q)
        if not Mods.move(MLDIR .. '\\' .. q.folder, MLDIR .. '\\' .. to) then return L'Не удалось переименовать: папка открыта в другой программе или такое имя занято' end
        local old, new, lines = q.name, to:lower(), INI.lines
        INI.move(old, new)
        INI.lines = INI.split(INI.first)  -- и в запомненном для «Вернуть всё», иначе мод после возврата потеряет свои настройки
        INI.move(old, new)
        if INI.first == INI.text then INI.first = nil else INI.first = INI.join() end
        INI.lines = lines
        INI.first = INI.first or INI.join()
        Mods.byName[old] = nil
        Mods.byName[new] = q  -- картинка карточки переедет к новому имени
        job.name = new
        if cfg.fav[old] then cfg.fav[old], cfg.fav[new] = nil, true; saveCfg() end
        if Tabs.put[old] then Tabs.put[old], Tabs.put[new] = nil, Tabs.put[old]; Tabs.save() end
        if Mods.off and Mods.off[old] then Mods.off[old], Mods.off[new] = nil, true; Mods.keepOff(Mods.off) end
        Mods.scan()
        if INI.enabled(new) then INI.switch(new, false); Mods.refresh() end  -- старое имя закрывала маска, новое нет
        Mods.relink(q, Mods.byName[new])
    end
    return Mods.start(m, job)
end

-- Оставить в моде только выбранные модели. want: имя модели -> true
function Mods.moves(m, want)
    local need, out = {}, {}
    for _, it in ipairs(m.items) do  -- один txd бывает общим у нескольких моделей
        for _, key in ipairs({ it.dff and it.name .. '.dff' or false, it.txd and it.txdName .. '.txd' or false }) do
            if key then need[key] = need[key] or want[it.name] or false end
        end
    end
    for _, f in ipairs(m.files) do
        local on = need[f.base .. '.' .. f.ext]
        if on and f.off then out[#out + 1] = { f.path, f.path:sub(1, -5) } elseif on == false and not f.off then out[#out + 1] = { f.path, f.path .. '.off' } end
    end
    return out
end

function Mods.choose(m, want, solo)
    local n = 0
    for _, it in ipairs(m.items) do if want[it.name] then n = n + 1 end end
    if n == 0 then Apply.say(L'Выбери хотя бы одну модель', true); return end
    local note = n < #m.items and m.title .. L': включено ' .. n .. L' из ' .. #m.items or L'Включён целиком: ' .. m.title
    if #Mods.moves(m, want) == 0 then
        if solo then Mods.solo(m) elseif not m.on then Mods.toggle(m, true, note) end
        return
    end
    local job = { note = note, enable = true, solo = solo }
    function job.run(q)
        local done, err = {}, nil
        for _, p in ipairs(Mods.moves(q, want)) do
            if lfs.attributes(p[2], 'mode') then Mods.recycle(p[2]) end  -- мод скопировали заново поверх старого
            if not Mods.move(p[1], p[2]) then err = L'Не удалось переключить модели: файл ' .. show(p[1]:match('[^\\]+$')) .. L' занят'; break end
            done[#done + 1] = p
        end
        if err then for i = #done, 1, -1 do Mods.move(done[i][2], done[i][1]) end end
        Mods.scan()
        Mods.relink(q, Mods.byName[q.name])
        return err
    end
    Mods.start(m, job)
end

local shell
function Mods.regNumber(root, key, name)  -- число из реестра Windows; только чтение
    local ok, v = pcall(function()
        local out, size = ffi.new('uint32_t[1]'), ffi.new('uint32_t[1]', 4)
        return ffi.load('advapi32').mm_RegGet(ffi.cast('void*', ffi.cast('uint32_t', root)), key, name, 0x10, nil, out, size) == 0 and out[0]
    end)
    return ok and v or nil
end

-- Если Корзины на диске нет, она выключена или мала, Windows молча удаляет навсегда. Ответ: true, если так и будет
function Mods.noBin(path, size)
    local key = 'Software\\Microsoft\\Windows\\CurrentVersion\\'
    for _, root in ipairs({ 0x80000001, 0x80000002 }) do
        if (Mods.regNumber(root, key .. 'Policies\\Explorer', 'NoRecycleFiles') or 0) ~= 0 then return true end
    end
    local vol, name = ffi.new('char[300]'), ffi.new('char[64]')
    if C.mm_VolumeRoot(path, vol, 300) == 0 or C.mm_DriveType(vol) ~= 3 then return true end  -- 3: постоянный диск
    if C.mm_VolumeName(vol, name, 64) == 0 then return true end
    local id = ffi.string(name):match('{.-}')
    if not id then return true end
    key = key .. 'Explorer\\BitBucket\\Volume\\' .. id
    if (Mods.regNumber(0x80000001, key, 'NukeOnDelete') or 0) ~= 0 then return true end
    local room = Mods.regNumber(0x80000001, key, 'MaxCapacity')  -- в мегабайтах
    return room ~= nil and size / 1048576 >= room
end

function Mods.recycle(path, size)  -- папка целиком в Корзину Windows, без окон поверх игры
    if Mods.noBin(path, size or 0) then return false, 'no bin' end
    shell = shell or ffi.load('shell32')
    local from = ffi.new('char[?]', #path + 2)  -- список путей кончается двумя нулями
    ffi.copy(from, path, #path)
    local op = ffi.new('mm_fileop')
    op.func, op.from, op.flags = 3, from, 0x40 + 0x10 + 0x4 + 0x400 + 0x4000  -- 0x4000: перед удалением навсегда Windows спросит
    local code = shell.mm_FileOperation(op)
    return code == 0 and op.aborted == 0 and not lfs.attributes(path, 'mode'), code
end

function Mods.run(file, args, mode)  -- запустить программу Windows; ответ больше 32 значит «запущена»
    shell = shell or ffi.load('shell32')
    return tonumber(shell.mm_ShellRun(nil, nil, file, args, nil, mode))
end

function Mods.explore(path)  -- открыть папку в проводнике
    if lfs.attributes(path, 'mode') ~= 'directory' then Apply.say(L'Папка не найдена: ' .. show(path), true); return end
    -- полный путь: иначе запустился бы explorer.exe, лежащий рядом с игрой
    if Mods.run((os.getenv('WINDIR') or 'C:\\Windows') .. '\\explorer.exe', '"' .. path .. '"', 1) <= 32 then Apply.say(L'Windows не открыла проводник', true) end
end

-- Удаление: включённый мод сначала выключаем и ждём ModLoader, иначе игра может читать уже удалённый файл
function Mods.remove(m)
    if not INI.ready() then return end
    if Mods.noBin(MLDIR .. '\\' .. m.folder, m.size) then Apply.say(L'Не удаляю: Корзина Windows выключена или мод в неё не поместится', true); return end
    Mods.refresh()
    if m.on then
        Apply.answered = nil
        Mods.toggle(m, false)
        if m.on then return end
        if not Apply.wait then  -- AutoRefresh или лог выключены: узнать, отпустил ли ModLoader файлы, нельзя
            m.restart = true
            Apply.say(L'Мод выключен. Перезапусти игру и удали его ещё раз', true)
            return
        end
    elseif not Apply.wait then Apply.answered = true end
    Mods.removing = m.name
end

function Mods.removeStep()  -- раз в кадр из main
    local name = Mods.removing
    if not name or Apply.wait then return end
    Mods.removing = nil
    local m = Mods.byName[name]
    if not m or m.on then return end
    if not Apply.answered then Apply.say(L'ModLoader не ответил, поэтому мод выключен, но не удалён', true); return end
    if m.restart == true then Apply.say(L'Мод ещё занят игрой. Он выключен: перезапусти игру и удали его ещё раз', true); return end
    if not m.folder or m.folder == '' or m.folder:find('^%.') or m.folder:find('[\\/:*?]') then return end
    local ok, done, code = pcall(Mods.recycle, MLDIR .. '\\' .. m.folder, m.size)
    if not (ok and done) then
        log(m.name .. ': ' .. tostring(ok and code or done))
        Apply.say(L'Не удалось удалить полностью: ' .. m.title, true)
        Mods.stale = true
        return
    end
    INI.load(); INI.state()
    if not INI.excludeAll then INI.switch(m.name, true) end  -- чтобы мод с тем же именем потом не оказался выключенным
    INI.del(INI.sect('Priority'), m.name)
    INI.del(INI.sect('IncludeMods'), m.name)
    Apply.commit({}, L'Удалён в Корзину: ' .. m.title)
    Mods.stale = true
end

function Mods.setPriority(m, v)
    if not INI.ready() then return end
    if INI.odd(m) then Apply.say(INI.odd(m), true); return end
    INI.set(INI.sect('Priority'), m.name, v)
    Apply.commit({ m }, L'Приоритет ' .. v .. ': ' .. m.title)
end

------------------------------------------------------------------------ подготовка модели к показу
local function srcOf(f, from) return { path = f.path, base = 0, size = f.size, from = from } end

local function locate(mod, base, ext)  -- свой файл -> включённый мод -> файлы игры
    local key = base .. '.' .. ext
    if mod.set[key] then return srcOf(mod.set[key]) end
    local best
    for _, o in ipairs(Mods.list) do if o ~= mod and o.on and o.set[key] and (not best or stronger(o, best)) then best = o end end
    if best then return srcOf(best.set[key], best.title) end
    local e = DB.find(key)
    if e then return { path = e.path, base = e.base, size = e.size, from = L'игра' } end
end

local function dropModel(v)
    if not v then return end
    for _, t in pairs(v.tex or {}) do release(t) end
    if v.mesh then release(v.mesh.vb); release(v.mesh.ib); release(v.mesh.white) end
end

local function buildModel(mod, it, limit)
    local v = { tex = {} }
    local ok, err = pcall(function()
        local src = it.dff and srcOf(it.dff) or locate(mod, it.name, 'dff')
        if not src then error(L'не нашлась модель ' .. show(it.name) .. '.dff', 0) end
        if src.size > 0xFFFF * 2048 then error(L'модель слишком большая', 0) end  -- и игра столько не прочитает
        local f = File.open(src)
        local fits, buf = pcall(alloc, src.size)
        if not fits then f:close(); error(buf, 0) end
        local okR, mesh = pcall(function()
            if not f:read(0, src.size, buf) then error(L'файл не читается', 0) end
            return parseDff(buf, src.size, it.kind)
        end)
        f:close(); free(buf)
        if not okR then error(mesh, 0) end
        v.mesh = mesh
        GPU.buffers(mesh)
        mesh.white = GPU.white()
        local where, txds = {}, { it.txd and srcOf(it.txd) or locate(mod, it.txdName, 'txd') }
        v.from, v.modelFrom = txds[1] and txds[1].from, src.from
        if it.kind == 'veh' then
            local p = GAME .. '\\models\\generic\\vehicle.txd'
            local size = lfs.attributes(p, 'size')
            if size then txds[#txds + 1] = { path = p, base = 0, size = size } end
        end
        for i = #txds, 1, -1 do
            local okT, list = pcall(readTxd, txds[i])
            if okT then for _, t in ipairs(list) do where[t.key] = t end end
        end
        for _, p in ipairs(mesh.parts) do
            if p.tex and where[p.tex] and v.tex[p.tex] == nil then
                local okT, t = pcall(GPU.texture, where[p.tex], limit)
                if okT then v.tex[p.tex] = t end
            end
            p.gpu = p.tex and v.tex[p.tex]
        end
    end)
    if not ok then dropModel(v); return nil, tostring(err) end
    return v
end

------------------------------------------------------------------------ звуки
-- Играем сами из памяти: игру и её звук не трогаем, файл мода не держим открытым.
local Sound = {}

function Sound.info(f)  -- что внутри wav; у непонятного файла bad
    if f.snd then return f.snd end
    local s = { bad = true, len = 0 }
    f.snd = s
    local h = io.open(f.path, 'rb')
    if not h then return s end
    pcall(function()
        local head = h:read(12)
        if head:sub(1, 4) ~= 'RIFF' or head:sub(9, 12) ~= 'WAVE' then return end
        local at, seen = 12, 0
        while not s.at and seen < 1000 do
            seen = seen + 1
            h:seek('set', at)
            local c = h:read(8)
            if not c or #c < 8 then return end
            local a, b, d, e = c:byte(5, 8)
            local size = a + b * 256 + d * 65536 + e * 16777216
            if c:sub(1, 4) == 'fmt ' then
                local q = h:read(16)
                local function n2(i) return q:byte(i) + q:byte(i + 1) * 256 end
                s.fmt, s.ch, s.rate, s.bps, s.bits = n2(1), n2(3), n2(5) + n2(7) * 65536, n2(9) + n2(11) * 65536, n2(15)
            elseif c:sub(1, 4) == 'data' then s.at, s.size = at + 8, min(size, f.size - at - 8) end
            at = at + 8 + size + size % 2
        end
        -- длину простых звуков считаем сами: байтам в секунду из заголовка верить нельзя
        local flat = s.bps and (s.fmt == 1 or s.fmt == 0xFFFE) and (s.bits == 8 or s.bits == 16)
        local bps = flat and s.rate * s.ch * s.bits / 8 or s.bps
        if bps and bps > 0 and s.at and s.size > 0 then s.len, s.bad = s.size / bps, nil end
    end)
    h:close()
    return s
end

function Sound.stop()
    if Sound.now then Sound.api.mm_PlaySound(nil, nil, 0); Sound.now = nil end
end

local RATE = 44100
function Sound.render(f, s)  -- wav целиком в памяти: 16 бит, 44100 Гц, с нашей громкостью. В модах бывает и 2021 Гц
    local h = io.open(f.path, 'rb')
    if not h then return end
    h:seek('set', s.at)
    local raw = h:read(s.size) or ''
    h:close()
    local step, from = s.ch * s.bits / 8, floor(#raw / (s.ch * s.bits / 8))
    if from < 1 then return end
    local src = ffi.cast(s.bits == 8 and 'const uint8_t*' or 'const int16_t*', raw)
    local vol, k, ch = cfg.volume / 100, s.rate / RATE, s.ch
    local n = floor(from / k)
    local tail = floor(RATE * 0.15)  -- тишина в конце: иначе Windows обрезает самые короткие звуки
    local bytes = (n + tail) * ch * 2
    local buf = alloc(44 + bytes)
    ffi.copy(buf, 'RIFF', 4); ffi.copy(buf + 8, 'WAVEfmt ', 8); ffi.copy(buf + 36, 'data', 4)
    local w32, w16 = ffi.cast(U32P, buf), ffi.cast(U16P, buf)
    w32[1], w32[4], w16[10], w16[11], w32[6], w32[7], w16[16], w16[17], w32[10] = 36 + bytes, 16, 1, ch, RATE, RATE * ch * 2, ch * 2, 16, bytes
    local out, eight = ffi.cast('int16_t*', buf + 44), s.bits == 8
    for i = 0, n - 1 do
        local x = i * k
        local a = floor(x)
        local b = min(a + 1, from - 1)
        for c = 0, ch - 1 do
            local p, q = src[a * ch + c], src[b * ch + c]
            if eight then p, q = (p - 128) * 256, (q - 128) * 256 end
            out[i * ch + c] = (p + (q - p) * (x - a)) * vol
        end
    end
    return buf
end

function Sound.play(f)
    Sound.stop()
    local s = Sound.info(f)
    local ok, err = pcall(function()
        if s.bad then error(L'это не wav', 0) end
        if s.fmt == 0xFFFE then s.fmt = 1 end
        if s.fmt ~= 1 or (s.bits ~= 8 and s.bits ~= 16) or s.ch < 1 or s.ch > 2 or s.rate < 100 or s.rate > 192000 then error(L'такой формат wav меню не играет', 0) end
        if s.len > 600 then error(L'звук длиннее 10 минут', 0) end
        Sound.api = Sound.api or ffi.load('winmm')
        local buf = Sound.render(f, s)
        if not buf then error(L'файл не читается', 0) end
        local played = Sound.api.mm_PlaySound(buf, nil, 1 + 2 + 4) ~= 0  -- сразу вернуться, без системного писка, из памяти
        free(Sound.old); Sound.old, Sound.buf = Sound.buf, buf  -- прошлый звук уже остановлен, но память держим ещё один раз
        if not played then error(L'Windows не смогла его проиграть', 0) end
        Sound.now, Sound.t = f, now()
    end)
    if not ok then Apply.say(L'Не проиграть ' .. show(f.name) .. ': ' .. tostring(err), true) end
end

function Sound.place()  -- доля от 0 до 1; закончился: nil
    local f = Sound.now
    if not f then return end
    local p = (now() - Sound.t) / max(0.05, f.snd.len)
    if p >= 1 and now() - Sound.t > 0.25 then Sound.now = nil; return end
    return min(1, p)
end

local VIEW = { weap = { yaw = 0.35, pitch = 0.18 }, ped = { yaw = 0.35, pitch = 0.06 }, veh = { yaw = 2.5, pitch = 0.28 }, obj = { yaw = 0.6, pitch = 0.25 } }

------------------------------------------------------------------------ интерфейс
local V, C4 = imgui.ImVec2, imgui.ImVec4
local ACCENT, GREEN, WARN = 0xFF5A4D, 0x3CCB7F, 0xFFB547
local CARD, CARDHOT, VIEWBG = 0x26282F, 0x2F323A, 0x565D6C
local open = imgui.new.bool(false)
local ui = { k = 1, cat = 'all', page = 1, tab = 'model', yaw = 0, pitch = 0, zoom = 1, search = imgui.new.char[64](), find = imgui.new.char[64](), pageText = imgui.new.char[8](), tabText = imgui.new.char[40]() }

local function rgb(c, a) return imgui.GetColorU32Vec4(C4(floor(c / 65536) % 256 / 255, floor(c / 256) % 256 / 255, c % 256 / 255, a or 1)) end
local function texId(t) return ffi.cast('ImTextureID', t) end

local function keyName(k)
    local ok, vk = pcall(require, 'vkeys')
    return ok and vk.id_to_name and vk.id_to_name(k) or ('#' .. k)
end

local function fitText(s, w)  -- обрезать с многоточием по ширине
    if imgui.CalcTextSize(s).x <= w then return s end
    local cut = {}
    for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do cut[#cut + 1] = ch end
    while #cut > 1 do
        cut[#cut] = nil
        local t = table.concat(cut) .. '...'
        if imgui.CalcTextSize(t).x <= w then return t end
    end
    return '...'
end

imgui.OnInitialize(function()
    local _, h = getScreenResolution()
    ui.k = max(0.75, h / 1080)
    local k, io_, style = ui.k, imgui.GetIO(), imgui.GetStyle()
    io_.IniFilename = nil
    local ranges, dir = io_.Fonts:GetGlyphRangesCyrillic(), getFolderPath(0x14)
    local function font(size, list)
        for _, name in ipairs(list) do
            if doesFileExist(dir .. '\\' .. name) then return io_.Fonts:AddFontFromFileTTF(dir .. '\\' .. name, floor(size * k), nil, ranges) end
        end
    end
    ui.body = font(17, { 'seguisb.ttf', 'segoeui.ttf', 'arial.ttf' })
    ui.small = font(14, { 'segoeui.ttf', 'arial.ttf' })
    ui.big = font(24, { 'segoeuib.ttf', 'arialbd.ttf' })
    ui.head = font(19, { 'seguisb.ttf', 'segoeui.ttf', 'arial.ttf' })  -- страница настроек: крупнее, чем в списке модов
    ui.note = font(16, { 'segoeui.ttf', 'arial.ttf' })
    style.WindowRounding, style.FrameRounding, style.GrabRounding, style.WindowBorderSize = 12 * k, 6 * k, 6 * k, 0
    style.PopupRounding, style.ScrollbarRounding, style.ScrollbarSize = 8 * k, 6 * k, 10 * k
    style.WindowPadding, style.FramePadding = V(20 * k, 16 * k), V(10 * k, 6 * k)
    style.ItemSpacing, style.ItemInnerSpacing = V(10 * k, 9 * k), V(8 * k, 6 * k)
    local function color(name, c, a) style.Colors[imgui.Col[name]] = C4(floor(c / 65536) / 255, floor(c / 256) % 256 / 255, c % 256 / 255, a or 1) end
    color('WindowBg', 0x15161A, 0.98); color('PopupBg', 0x1C1D22); color('ChildBg', 0, 0)
    color('Text', 0xECECF0); color('TextDisabled', 0x9599A3)
    color('FrameBg', 0x26282F); color('FrameBgHovered', 0x32343D); color('FrameBgActive', 0x3A3C46)
    color('Button', 0x2A2C34); color('ButtonHovered', 0x3A3C46); color('ButtonActive', ACCENT)
    color('Header', 0x3A3C46); color('HeaderHovered', 0x32343D); color('HeaderActive', 0x464854)
    color('ScrollbarBg', 0, 0); color('ScrollbarGrab', 0x3A3C46)
    color('CheckMark', ACCENT); color('SliderGrab', ACCENT); color('SliderGrabActive', 0xFF786C)
end)

local function button(label, w, h, tone)
    if tone then
        local c = imgui.Col
        local r, g, b = floor(tone / 65536) / 255, floor(tone / 256) % 256 / 255, tone % 256 / 255
        imgui.PushStyleColor(c.Button, C4(r * 0.85, g * 0.85, b * 0.85, 1))
        imgui.PushStyleColor(c.ButtonHovered, C4(r, g, b, 1))
    end
    local hit = imgui.Button(label, V(w, h or 0))
    if tone then imgui.PopStyleColor(2) end
    return hit
end

-- Иконки рисуем линиями: шрифт со значками не нужен, и при любом размере экрана они чёткие.
-- p(x, y) — точка относительно центра кнопки, u — единица размера.
local ICONS = {
    undo = function(draw, p, u, c, t)
        draw:PathClear()
        draw:PathLineTo(p(-6.5, -2.5)); draw:PathLineTo(p(2, -2.5))
        draw:PathArcTo(p(2, 1.75), 4.25 * u, -1.5708, 1.5708, 14)
        draw:PathLineTo(p(-2, 6))
        draw:PathStroke(c, false, t)
        draw:PathClear()
        draw:PathLineTo(p(-2.8, -6.2)); draw:PathLineTo(p(-6.5, -2.5)); draw:PathLineTo(p(-2.8, 1.2))
        draw:PathStroke(c, false, t)
    end,
    refresh = function(draw, p, u, c, t)
        draw:PathClear()
        draw:PathArcTo(p(0, 0), 6.2 * u, 0.35, 5.35, 28)
        draw:PathStroke(c, false, t)
        draw:AddTriangleFilled(p(7.4, -1.9), p(1.6, -3.3), p(6, -7.6), c)
    end,
    gear = function(draw, p, u, c, t)
        draw:PathClear()
        for i = 0, 7 do
            local a = i * 0.785398
            for _, q in ipairs({ { -0.27, 5.3 }, { -0.17, 7.6 }, { 0.17, 7.6 }, { 0.27, 5.3 } }) do
                draw:PathLineTo(p(cos(a + q[1]) * q[2], sin(a + q[1]) * q[2]))
            end
        end
        draw:PathStroke(c, true, t)
        draw:AddCircle(p(0, 0), 2.4 * u, c, 16, t)
    end,
    close = function(draw, p, u, c, t)
        draw:AddLine(p(-5, -5), p(5, 5), c, t)
        draw:AddLine(p(-5, 5), p(5, -5), c, t)
    end,
    check = function(draw, p, u, c, t)
        draw:PathClear()
        draw:PathLineTo(p(-6, 0.3)); draw:PathLineTo(p(-1.8, 4.6)); draw:PathLineTo(p(6, -4.6))
        draw:PathStroke(c, false, t * 1.15)
    end,
    pencil = function(draw, p, u, c, t)
        draw:PathClear()
        for _, q in ipairs({ { -6.5, 6.5 }, { -5.4, 2.4 }, { 3.2, -6.2 }, { 6.2, -3.2 }, { -2.4, 5.4 } }) do draw:PathLineTo(p(q[1], q[2])) end
        draw:PathStroke(c, true, t)
        draw:AddLine(p(0.9, -3.9), p(3.9, -0.9), c, t)
    end,
    open = function(draw, p, u, c, t)  -- открыть в другом окне: рамка и стрелка наружу
        draw:PathClear()
        for _, q in ipairs({ { -0.6, -5 }, { -6, -5 }, { -6, 6 }, { 5, 6 }, { 5, 0.6 } }) do draw:PathLineTo(p(q[1], q[2])) end
        draw:PathStroke(c, false, t)
        draw:AddLine(p(-1, 1), p(6.2, -6.2), c, t)
        draw:PathClear()
        draw:PathLineTo(p(2.2, -6.5)); draw:PathLineTo(p(6.5, -6.5)); draw:PathLineTo(p(6.5, -2.2))
        draw:PathStroke(c, false, t)
    end,
    heart = function(draw, p, u, c, t)
        draw:PathClear()
        draw:PathArcTo(p(-3.1, -1.8), 3.5 * u, 2.378, 5.80, 14)
        draw:PathArcTo(p(3.1, -1.8), 3.5 * u, -2.658, 0.7636, 14)
        draw:PathLineTo(p(0, 6.5))
        draw:PathStroke(c, true, t)
    end,
    heartOn = function(draw, p, u, c)
        draw:AddCircleFilled(p(-3.1, -1.8), 3.5 * u, c, 20)
        draw:AddCircleFilled(p(3.1, -1.8), 3.5 * u, c, 20)
        draw:AddQuadFilled(p(-5.63, 0.62), p(-3.1, -1.8), p(3.1, -1.8), p(5.63, 0.62), c)
        draw:AddTriangleFilled(p(-5.63, 0.62), p(5.63, 0.62), p(0, 6.5), c)
    end,
    menu = function(draw, p, u, c, t)
        for y = -5, 5, 5 do draw:AddLine(p(-6.5, y), p(6.5, y), c, t) end
    end,
    sort = function(draw, p, u, c, t)
        draw:AddLine(p(-4.5, -6), p(-4.5, 6), c, t)
        draw:PathClear()
        draw:PathLineTo(p(-7.5, 3)); draw:PathLineTo(p(-4.5, 6)); draw:PathLineTo(p(-1.5, 3))
        draw:PathStroke(c, false, t)
        for i, x in ipairs({ 7.5, 5.5, 3.5 }) do draw:AddLine(p(0.8, i * 5 - 10), p(x, i * 5 - 10), c, t) end
    end,
    plus = function(draw, p, u, c, t)
        draw:AddLine(p(-6, 0), p(6, 0), c, t)
        draw:AddLine(p(0, -6), p(0, 6), c, t)
    end,
    play = function(draw, p, u, c) draw:AddTriangleFilled(p(-4, -6), p(6.5, 0), p(-4, 6), c) end,
    stop = function(draw, p, u, c) draw:AddRectFilled(p(-4.6, -4.6), p(4.6, 4.6), c, u) end,
}
for name, q in pairs({ prev = { -1, 0 }, next = { 1, 0 }, first = { -1, 3.2 }, last = { 1, 3.2 } }) do  -- одинарные и двойные стрелки
    ICONS[name] = function(draw, p, u, c, t)
        for _, x in ipairs(q[2] == 0 and { 0 } or { -q[2], q[2] }) do
            draw:PathClear()
            draw:PathLineTo(p(x - 2.4 * q[1], -5)); draw:PathLineTo(p(x + 2.4 * q[1], 0)); draw:PathLineTo(p(x - 2.4 * q[1], 5))
            draw:PathStroke(c, false, t)
        end
    end
end

local function icon(name, at, w, h, size, color)  -- значок в середине прямоугольника
    local u = size / 32
    local function p(x, y) return V(at.x + w / 2 + x * u, at.y + h / 2 + y * u) end
    ICONS[name](imgui.GetWindowDrawList(), p, u, rgb(color), size * 0.0525)
end

local function iconButton(name, tip, tone, size, faint)
    local s = size or 40 * ui.k
    local at = imgui.GetCursorScreenPos()
    local hit = button('##icon_' .. name, s, s, tone)
    local hot = imgui.IsItemHovered()
    icon(name, at, s, s, size and s * 1.15 or s, faint and 0x5A5D68 or (hot or tone) and 0xFFFFFF or 0xC9CCD6)
    if hot and tip then imgui.SetTooltip(tip) end
    return hit
end

local function wrapped(text, tone, edge)
    imgui.PushTextWrapPos(edge or 0)
    local r, g, b = floor(tone / 65536) / 255, floor(tone / 256) % 256 / 255, tone % 256 / 255
    imgui.PushStyleColor(imgui.Col.Text, C4(r, g, b, 1))
    imgui.TextUnformatted(text)
    imgui.PopStyleColor()
    imgui.PopTextWrapPos()
end

-- Выбор мода и модели -----------------------------------------------------
local function clearView()
    dropModel(ui.model)
    for _, t in ipairs(ui.sheet or {}) do release(t.gpu) end
    ui.model, ui.sheet, ui.err, ui.loaded = nil, nil, nil, nil
end

local function pickItem(i)
    clearView()
    ui.item = i
    local it = ui.mod and ui.mod.items[i]
    if it then
        local v = VIEW[it.kind] or VIEW.obj
        ui.yaw, ui.pitch, ui.zoom, ui.spun = v.yaw, v.pitch, 1, nil
        if not it.model then ui.tab = 'tex' elseif ui.tab ~= 'tex' or ui.auto then ui.tab = 'model' end
        ui.auto = not it.model
    end
    ui.reveal = true
end

function Pic.texture(f, m)  -- картинка для меню: та же, что увидит игра; прицел показываем целым
    local p, S, w, h = Pic.pixels(f.path, 512)
    local kind, held = Pic.kind(f, m, p, S, w, h), nil
    if kind == 'site' then
        if w ~= S or h ~= S then p, S = Pic.pixels(f.path, 512, true) end
        if not Pic.whole(p, S) then p, S, held = Pic.mirror(p, S) end
    end
    local t = track(make(function(pool, usage) return T.CreateTexture(GPU.dev, S, S, 1, usage, 21, pool, ppv, nil) end), 'CreateTexture')
    if method(t, 19, 'LockRect')(t, 0, locked, nil, 0) >= 0 then
        for y = 0, S - 1 do ffi.copy(locked.pBits + y * locked.Pitch, p + y * S * 4, S * 4) end
        method(t, 20, 'UnlockRect')(t, 0)
    end
    return t, S, kind
end
if jit then jit.off(Pic.texture, true) end

function Pic.small(f)  -- большая картинка для меню: уменьшенная, без полей. Целиком десятки таких не поместились бы в памяти игры
    local p, S, w, h = Pic.pixels(f.path, 1024)
    local s = min(1, S / max(w, h))
    w, h = min(S, max(1, floor(w * s + 0.5))), min(S, max(1, floor(h * s + 0.5)))
    local x, y = floor((S - w) / 2), floor((S - h) / 2)
    local t = track(make(function(pool, usage) return T.CreateTexture(GPU.dev, w, h, 1, usage, 21, pool, ppv, nil) end), 'CreateTexture')
    if method(t, 19, 'LockRect')(t, 0, locked, nil, 0) >= 0 then
        for i = 0, h - 1 do ffi.copy(locked.pBits + i * locked.Pitch, p + ((y + i) * S + x) * 4, w * 4) end
        method(t, 20, 'UnlockRect')(t, 0)
    end
    return t, w, h
end
if jit then jit.off(Pic.small, true) end

function Pic.drop()  -- освободить картинки открытой вкладки
    for _, t in ipairs(ui.pics or {}) do if t.own then release(t.tex) end end
    ui.pics, ui.pic, ui.book, ui.fav = nil, nil, nil, nil
end

function Pic.trim()  -- в начале кадра: держим картинки последних страниц, а не все сотни сразу
    local loaded = {}
    for _, t in ipairs(ui.pics or {}) do if t.tex then loaded[#loaded + 1] = t end end
    if #loaded <= 45 then return end
    table.sort(loaded, function(a, b) return (a.seen or 0) > (b.seen or 0) end)
    for i = 37, #loaded do
        local t = loaded[i]
        if t.own then release(t.tex) else imgui.ReleaseTexture(t.tex) end
        t.tex, t.own = nil, nil
    end
end

function Pic.lost()  -- видеопамять уже освобождена целиком: забыть адреса
    for _, t in ipairs(ui.pics or {}) do if t.own then t.tex, t.own = nil, nil end end
end

local function pickMod(m)
    Sound.stop()
    Pic.drop()
    ui.mod, ui.pics, ui.auto, ui.sel, ui.name = m, nil, true, nil, nil
    imgui.StrCopy(ui.find, '')
    pickItem(1)
    if Pic.gallery(m) then ui.tab = 'pics'
    elseif #m.items == 0 then ui.tab = #m.sounds > 0 and 'snd' or #m.pics > 0 and 'pics' or 'model'
    elseif ui.tab == 'pics' or ui.tab == 'snd' then ui.tab = m.items[1].model and 'model' or 'tex' end
end

function Mods.relink(old, new)  -- файлы открытого мода переехали: показать его же, но уже с новыми путями
    if not ui.mod or ui.mod.name ~= old.name then return end
    local tab, i = ui.tab, ui.item
    clearView()
    Pic.drop()
    ui.mod, ui.pics, ui.sel, ui.name, ui.reach = new, nil, nil, nil, new
    ui.tab, ui.item = tab, new.items[i] and i or 1
end

-- Какие модели отмечены галочками: таблица, сколько их, отличается ли от того, что лежит в папке
local function selection(m)
    if not m.pick then return nil, #m.items, false end
    if not ui.sel then
        ui.sel = {}
        for _, it in ipairs(m.items) do ui.sel[it.name] = it.on end
    end
    local n, dirty = 0, false
    for _, it in ipairs(m.items) do
        if ui.sel[it.name] then n = n + 1 end
        dirty = dirty or (ui.sel[it.name] or false) ~= it.on
    end
    return ui.sel, n, dirty
end

WEAPON['*fav'] = 'Любимые'
local function gunFits(m) return not ui.gun or ui.gun == '*fav' and cfg.fav[m.name] or m.guns[ui.gun] end

local function jumpTo(m)  -- открыть другой мод на той же модели и показать его карточку
    local was = ui.mod and ui.mod.items[ui.item or 1]
    if ui.cat ~= 'all' and ui.cat ~= m.tab then ui.cat = 'all' end
    if not gunFits(m) then ui.gun = nil end
    imgui.StrCopy(ui.search, '')
    pickMod(m)
    for i, it in ipairs(m.items) do
        if was and i > 1 and it.name == was.name then pickItem(i); break end
    end
    ui.reach = m
end

-- Режим для слабых ПК: модели и текстуры модов не загружаются, вместо них иконка. У оружия это значок из файлов игры,
-- у остального картинки ниже.
local Lite = { pics = {}, want = {} }
-- Иконки пользователя: PNG 512x512 в виде текста (base64), чтобы скрипт оставался одним файлом
Lite.png = {
    weap = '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',
    ped = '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',
    car = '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',
    bike = 'iVBORw0KGgoAAAANSUhEUgAAAgAAAAIABAMAAAAGVsnJAAAAMFBMVEXV197V197V197V197V197V197V197V197V197V197V197V197V197V197V197V197HmTeJAAAAEHRSTlMAESIzRFVmd4iZqrvM3e7/dpUBFQAAE79JREFUeNrtnX+opFUZx+/M3dV+QkutEv3gRiwZVJhgW0jdt5JgjUqzPyrDmaQCMU0QQjOaayAWpGk/NESaG0mLEbZgaIQxtz8kRPohhBi1XszSP9q9/uFa7t67M92ZvffOOe/zPOc8z5nzY3Z6Pn/OnPO+33Pmnec5z3N+vHNziqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIM2eOmtLz03L/m4uijV5QWmJqvDNz07y2tMDFv8nTAYPDT0hLTcqa3A/rt0hqT0nze2wMvldaYlq63AwbLpTUm5RP+DjheWmNSXunvgMFSaZEp2c3ogP+UFpmSxqq/A/rnllaZkg7jEVgpLTIl72J0wH9Li0zJyxkd0F8orTIhuxgdMNtDgR6jA46VFpmSFqMD1kuLTIk/INykKq0yIf6AcJNDpVUmhBEQzrgR6DI6YKaNACMgnG0jwAkIZ9oIcALCmTYCnIBwto1Ah/MIVKVVJoQTEM60EeAEhDNtBOaxabH/KyOAzYv2WEagcRX68SzQ4hiB+VtnN1XwKoYR2H3/YPCP/NLyAIZH0Ai87U+DWZ45W/UZgQOjMPLka0qIywFYOmAbgcZVWx+3y8hLD8gUWUZg0/w5jONMADJFphEYmj/aOM4GDZApqna+G5m/LU6Uk5iY75JG4IDZN7M7awJipK2Hfcf8bbFUVGVCQIx0ygiMzd8WjxfWmYz5egeMjIBh/raY3eUDv0SMgGn+rAdjFlmERuAANolQlRY6EQ16eTBIF69fhTT/dJ47brzn2784/JSdCKnGX7Nmzgenb0DYvPKPnp+zx+uA0zQg3I81fzB4wSjS4nXAaRkQNr5MtMYc2YKkCEG7VCvCmf8x2RpjTdwZzA44/QJCR/sHt4+LseaMBqdhQNi4zdEa06Z3eB0QOSBMv1Pnc67WmGujWctnogeEv/37b+771le/eOF5exJZ15exW8NaPjOIHRB2t5WsHX7s5z+65Uuf+vBb4j4UXUdT7Nawls8MYgeELXD9taMxH4o3eFrztFEWJEVw4gaEb6ZvZDwUwZdvwnjOxlwZzJo4jh0QvoJzy7Xg3Vzv913aHNixJo4HkQNC5vDjprCr7/L/ra8dl4ZJEZzlKC2X3fRkO+jql/uvbJo0kBTBiRsQ+v6kW6xXAdfmODbTpLHW0MUOCJmmd3B8Ic21N4zyrDV0sQPCFrMDBs+Jb8szahePK3CTIu2I7Xf5wRqPCK/c6LEuu2JUYf4fowaELD94CqEzfAfvqi8aVVq8KlEDQm4YPkTkDOdXeRc1xzXMpEjUgJDrfIeInOHHuVetxnWYv0bcgJD5vxshcIa7maGN9Y/mJkWWYnYA1w+O4DvDDvuaL8hrRQ0IW5IOYDtDdxrAwvxHM31S1ICQ7wdHMJ1hV3BJIzPK7LeoAaHAD45gOUNfGsDCyIxykyJVxA6Q+MERDGfoTQNYmMFNl1dlOWIHSPzgCIYz9KYBLMzMKDMpEjUgFP1aQ7zOkJEGMDHdOjMpEjUgFPnBET5nyEgDWCyNq3LzEzEDwpa0/T5nyM1v72BmRplJkXbEDhD6wRFOZyh+pMzMKDMpEjMglPrBEQ5nyM1tjjEfaGZSJGZAKH5iR5DOkJkGsDAyo6yNhXEDQrEfHEE6Q2YawMIc2/OcUtSA8CKZ19qCcIbcNICFObZv8aosReyAuXNCRBPOkJ0GMDEzo6/mVYk7Q3hWL0Q25gz5aQALIzPKHJpHXjK6i+l+bR6BG+A6IdexMqPMpEjsJaNgVTIL/xZIJmZmtOMv3v/bXR+K3AH0Sq4smL+nb2A2bH2S1RyfzdJUgmqsw5kUSdb6Ie8LM2BRMIa2dFIkaeuHIMvTc2FmRrtoieStH7K3l7XVBubQdhF+naX1Q3aBLRq5MDKjMDo7kaf1Q5pB7jACRmYUBic5d8vVt2nlwszy9cC3VcYemLsof+sHdmYUJkXyrpB+72r+9lvxLUyKZF4hfVYJd7g0vj9MiuTeLLY7KDaaDDMzCn+AKnMPuNb4J8LMjMI3EWTfJtH8eu4OMDOjcOV8/m0Sjcty94CRGYV52hI7RsNSheEYSS4kKVIV6IGwVGEwZpKrA74tslcqLFUYipkZhZPEZfZKhaUKQzEyozApUmjbeFiqMJCV8X2RpEhVpgdypgrNzGgXfFtsw2S+VKH5lC+Cb8ttmMyXKqzGN4VJkYJnR2RLFRpPObJyvirWAdlShWZmFN6y5K7pTKlCM/MFkyJFd02zU4XON+p5J9KMzChcOV/2ABluqvDznrcqWuyt1zYyo8hKkapY60fwUoUrkkuCX9nMjELLW/roBFaqUPSSHJD3OO76svzRCZxUYV8wgwHP0DMzozApUv4UKU6q8Hb/ZbZBpoGXxt8ii9eq2A0Sw0gVvuC/yjYfgLWNzCh8PoobgTlOqlDwnCLPk2lC4ILT4kZgjpMqvNh/kVNg+0TNzChMipQ3AkP2e0aFv+NeCN0kaGRGkSW3VYL2yGl+ZtXVAWxHiL6G2MiMIkmRKTACI/a6HgKuI0SM3MDOjHbBt9NgBEY4B8ZMR4ivhTIzo4vg2+kwAiMcw0KmI0Sc4BDDhiLr+KskjQmCzhEwfyZiULUyLoG4iWkxAkPolDnLEVKHJZiZUdjHU2MEhpDDwhVObWqnvPn8tJzflqdJ9ADLEaJOcOA9TqBK05RA5rtoGziOEHeCA9uEIkmRaTICm8z30EYwHCG5INiquwq+niojsMluNEXAcISEE6ztBYL/k+kyApucjT3KDJWUC7HtB3LGYpWmHeFcgDXD6wjJE4PsrUBIUmTKjMAm1yDN8EaE5HExdtchpjK/EaidAQ7ADKHXEXKc4BCYFNkp4dMVg8b519/98OGnjh5+7L5bLiV9G2LQfY6Q5QSHIMcJVFxdE7PvBus87CMHP0kU/BhU6XGEPCc4hyZFDrF1Tca+e2DS+tEr0KLNnveXrMFzgnPott4Ntq5JmL8RfUj7D52LlYa/07p7ToxygvBgCN4iJUJXOPt71K02rsPKd0A52aToNnA/7CKrAyhdgTScq2IejLdhFtAGV2YeJ0DoCsM3Ff4k8rgFbZkGbMALc89YJHSFsMs7+3OiApWCNs0DsEFOj18d0RXAPMPsIHeSnRxEsIzoaQnqx+gBTvs37wSetuZqUJMt+tgzzH3xBKFLStP1MgADeHhChEcAPR1JdtJXyNm3Fldz7/REveb85I4APRSCe8YipUsGGtviPFCvO7kjaKOaOrKLAF0SzhT8iv1ra5WZ59/QIE5wCPPFE6QuAciY3sF63eDIzySzeREVJT7mCOjig6U2HDxbqx50IpUBkevhnrFI6mLzeqniO+z6jQmXFFO/nPjJuoO4kAfZH2DI+oJ9BSrI5XEcVRVDFxMkreHjL/YVxIdzWlCHRE6ui8cZAX6837avMdEOI8J6x9DFohMiupb8FHosC+qMyBi6OAgOQjZZsi4iiF0BhBOMootDoBOvWa5u2FWGEE4wji4/8lMgt7DTuBP8B3AnGEmXn+BRnN3V4X6A+Mki6fIS+E8bsmRdqBd6GdwJRtPloxN+I9vgMs+E5eqNpsvDRIFc27xSaDyAO8F4ujxMFMr/07wSOennAT8fMp4uN+J4y8Kaztq7GnaRlcS63IheBgAxFgMEn0BUpdXloTvZjXY8TjP4FC78rLBYunxMFsQNdsyNcw25m2dS6vLCfKcBzSkfPskBXEsJdfnpTXqj4aqV8Md/QDnBKLoY+JKO/bU1nzW+dpLHf0A4QW8ylKOLgzORdeSuL5y3Z89bP3ID/vb4LZ6Z8Py5FbGuIZf4dbE6oEdfYOPmhe1SzU87btWfcFYIXVbo0HWKQ15drP+Aw9b+3gpR050uhur0+4Bjfl1tRgeQIXz/3nrRA4kOE0FXVPlTC+t+XZwj6KmIu/9NWPacND2AJi8YmYDKq4vxNh5yUvd7WOm3h7bRBTpo50w2H/LqQlcc2FDx66/w4h8NbaUDNHLnxNXH/LqWvR2wiFd8jir/jcBWOkD/qIQui3W/Lv/OBXwuY4N8dObjnymEOkHWHEvl1eU9kZl4w8xP6BriKVQfqBPkvfnmkF+XzwjgfzVnPq0T2FAK9CnlpdaO+XUtezoAj7jarioTR6k1UCfIiwTX/bp8ESHqbYlZqm1awW3FwDNXzPmAyqvLMxLAl2B5dvwI3yboAVXIXRpmzaehOWTPe/nQOr43+LyOqY4H6gS5+XB7bS26D6ftbAu6FtsTRUc+eh0ViOpC1jDbHgTNILh3mS0iNdyuc6LMDwK+Ng7VhXmGyqqGDR7cQ6EOUsOZTZ4s84OA74JDdWFjA/v3fSNSwj1FhgyfnPFD/DcPLAt09eCndv9hERSx/HKrAqLI0WOxH/8B1d2ELmTmtTaM7CAVXT8oZjVWyNLRH/8B5aYJXZhprKyK2Np6l03Hrkh2WJIXb+ApG0IX5hxtI+A3EzbIgJNcrpjm5TNtkS7ENNSMaBeWcA2GW+ziKR7/AWmhKF3ISKdmBJCucw3su7D4Elow1XtnCHGULixRWlk1kTU1rjlS+EihoUmix39A/j8pXZhxtC+BLClw+EGkNNZdiR7/IbjFJXVhMZLXCDgWSiBWFRmYJXztEvF00ro68JuaEUDGCnRwizxRK6BQijzwNoTFpXVheZLKqouMBOiBABJdgMITrNTzQ0ijdWFqbCOAdN4y2QFIby3UioS8SJwNlaygdWHLpux/bRMWWCE7AL7eFVhMLL6KBuWhHbq68Co1IwA9yNP16++wCMrWh+ZJHwBykOrQBb+qGwGYTaQzAi1Qtu4EkloAMuxw6MKSInY/QjdADwXhyLJuloOX/nIgh2gOXdiWDPtXg46CznHCp2WlViJsHuzfX2MVI6MUl64evI5tBKAFpTPjXVC2NkkRtAXmyM0LvLmTpRBd2DNp/ZXgFgs6GIA5xJpjDlj7feSHC8ysNp2xd+nypjzgQIDO8vZA2bZdwPcadMDGnQvDeqwnh/5runRhfbtsVoZPH71UyvtiS6ENPPmzrYeR1QErYboQs/RnszK8NxkOIrFVzTF1OA3Zof/B7Xqsye1aZ3N1IUkRa6QD703+1+CN6pFjl9OQ8Y0cIiD0P9OtC0mKWO4EjpYlHVArKtsKO67N2elAr+J060KiHasDkPd2kB3gLZqyA5boDnDqQjblpOuALrfttdqMDnBMW3t0wWHS44LasqKybYvj2oytU445eI8uONY9JKhtFV0FRRfsEtTBlzgnJR2w4ugAty441LPGrxMZwbobXOS1HNyo8ZT3LWOVpAMsXbCFVtJP4Ab9AyHRMVbmgMP/mjG6/V5dXWcDBQMh/1DYtWnjKPgk2qHPHl2LtS/taE8yFPYGQ7Q1P3Lz2eAz76pMLh5d9RDNDqslwVAXlK2v2esQzd8M+SRhpxCPrvpDvmRVlujyJ0TQnOipkE+SeBDi02V30IZt4yS6/CkxZM3JyTtPmWRJ6kmIT5f9s9TG1BJdLVAWzIzVi5w8+O6tbyTJRyE+Xdbhjf3KrizRtQjKgqfFtqn9gzsRryj9LMSr653GV/+qVZboYkyMmOc49X99ifGFZAJCiFdXc+wnwM4GiS7G1Nhcs4s2XzYFJcSv64zVbVU31fVKdHEmR7deOdx/tHaCuWgSUghD1zmneqD//XpdkS7W9Phc88o/rMHTy0XT0EI4uvbe8/yg/1d4qLpIF2+BxGZ0gozcF2Fd1gumOPB0vfbC85AoR6SLuUQGpQuqCs7s8JBPF3ORFE+jc1GujGy6YHdxD2ASLkcTkk1XCxZnHjshXJAoJJsuwVLZGshvxD2xg0E2XaLF0ibSRclCsumSLZc3kC5LF5JNl3DDxJhO6E/EI58u6ZaZbYHSrSlSsunCeoxxBJd8c5KQbLoWkRqM3KZ8e5qQbLpCNk4GbVAUkk0XuprJm9sL2KIqJJuuoM3TIZuUheTTFbJ9/nKsTrSceGZd0Q5QiDgQzqor2hEay8IWTouuaIeoRBwH5tUV6RidaBOj2XUt4h0nPUgp6jAoq65IR2kthza0uK44h6lxIhUZ+XRFOU4v8iggqy76QMUf1ItOdnChkGy6ohyp2Y7V7BK6enR97qGq0ZZHFdEV41jdFB2QTVeUg5UTkE9Xz3MZL0n+ARl1ZTvEXEg2XdmOsReST1d3svtEnBUtpCvbqyyEZNOV7WUmQvLpyvU6GynZdGV7oZGQfLo64feJOiVWTFe2l5oJyacr12vtpGTTle3FhlOrK7CrEz8AGXVle7np1OrqhNwnqQvIrCvbC46nVleuV1xPrS75S843FuI2tbQu8bsjAl9zP726rpHd59mYrZwKXfM9yX3Wo0+Hldd1psDi9pOkgkvruoB/owditW66dF3Nvc8TcVo2dbqat/Hu89JCjGZNo6551tE5J7IZwPy6OHc6UU1+n+nVtct7kHSJ9ufU1bzVfZ8nsz//uXU1LnPd58Goq4KnVNf+HnWbjesi3maKdc3fiA6++g8VevwL6Nr3HXgoV30PfQky6tpnrz85cnAKmj8ko67G+dff/fDhtbXDj913y6XFbB8kry7fyV+lmFZdiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoiqIoijIx/wOilNKqz8UYGQAAAABJRU5ErkJggg==',
    heli = 'iVBORw0KGgoAAAANSUhEUgAAAgAAAAIABAMAAAAGVsnJAAAAMFBMVEXV197V197V197V197V197V197V197V197V197V197V197V197V197V197V197V197HmTeJAAAAEHRSTlMAESIzRFVmd4iZqrvM3e7/dpUBFQAADq9JREFUeNrtnVmMXEcVhrt7xg7bAzbJA6vGChiwCGAkEgiLO0YQCEisIkhgegJ5iEAsUTDCETAji4AiRWwCEiGgBwQxKIRAWBRQoAcJJGMUFiEQcYhbLGJJbCOxezzdl+nujN331HZqu1Xd/X9vM327bp2/7606darqVK0GAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEww27KkMvPnrj12MkNOHHp6NfY3vlZkyn3VKPD21Haq+XMV9p+T2kod76xAgFZqI3X8J779jb+nNlJHfyG6AA9JbaOelegCPC21iXr+EV2ApdQm6vlvdAE6qU3Uczq2/fVuahP19B4eW4CsO4GNbgACRBag1k1top7or8DMN4LoBmfeEZp5V3jmB0MzPxxGQGTmQ2K1xm2p7VSxVlFYOEhYnFZ+gsLitRATI9tJZ9LfMUETIyGgg6r4g5jMgAAQAAJAAAgAASAABIAAEAACQAAIAAEgAASAABAgdY0qBgJAAAgAASAABIAAEAACQAAIAAEgAASAABAAAky3AHWrZXLTpcX2F77n03feJa6sLAhjH/3uex/cm7ragXjEVV89Ri1l0T/8ytR196d+4Wc89hb0vzThb0L90lvdrR/y24XUNvhwoa/5G/xtIbUVzszf4G/+Bn+d1LfgxT8PYn9R/Dq1JU403hvI/A0+ltoYB84LmWWn10xtjjVP7Aa0v6pdQAF5duhthcupLbLjssDmF8XaRPUE4e0vis+nNsqCGPYXpyfnEbg4hv1V7IcOxJMibas+ldowJlu7ceyvaEOwN/Oh3F+Rf6e2jUO9Hc3+ol/dllh39sWzvyh+mNo6M7ti2j8BzeCWblQBilekNtBA/SNx7S9+mdpCA8+NbH+4dyDOLvut8RPLNANUc/uLrr/z3mMn7v3pTVfuCFDcWWL2gJv49wPnXjs2Q3Hi0CUBDN/kKfHt986Q1XhLt1xg/+aFELYPmO/Kaly6WflPaQIQw1vkmSBppyRMd/+bwthvyqrTP7L/BSXrpNlCtp9/uX4a6aM+VXyJtOj+J4LY/yCt+b3By1aeCldOhO/saAr6p0cVX68q9NsehW6ibwHvGLY1TAFq85oERWvuVXyDutQfu5e6yaM05p++ZnQNVwDtiNJ5QPRSTQ2Lb7mWukm9oy788Gad2QLUHqkubcWxhoZRyhcci91E3QX2v3jmIr4AmnyVjo2AyUnr+0VbGspntnfw7FUWAqhT1bl5w42O3v6N99Qr2HCB0v6rx66yEKDWVpXo5gkwMt/5zD0pH4DeFeOX2QjwGGVFlx0qqGlTzuIxAatqAUq/v50A88p6OgyJzS/AgNML9iWPqCsegP5Bcp2FAOp3wCFb5vM49hfFr+xLHvFoRYHfJNdZCaBM22ufMnkLc5jedw04KRw3YVmHlQDqtL1N2/q9kWe/c9xdMQo4JRhoJYC6Efi6Zf22cu0vikXLokcsSctabwoXWgmgPsDgX5b1a/EFcHoEtsjLknQqVgKoW0HLRoDbAgxxaQWeLy1Jtq7LToCWspbNAPVT8EerokdWSftAaZ9qJ8BTlbW0agQaXRsBerJ665G31suyS+0EeJiyllaNgKqPVmAfdZXOhcj9ajsB1P2gVSPQthPAeqwl7a168pGVnQCaGFuTXz+LPnDEIr/sIY+VFXK7/Fo7ATRVt2gEFC1JXxl//gO/7CEyL1C1os1OAEX3OsCiEejIrP/J/mfsUMWfLTtZ6c+kCl3bCTCnFoBfSVn97jszESCbJrB8B2Sd7P9UF9sJoDvCosmtn+QN+M7YfetvFT+3ewc6ktopo2vhBGA3AuIbSuK/YqzYKvAuC92pp+/sBNCdZcVtBMQ+6kf0kpcJlzSZhQ+QvQHq8Go4AbirRgVn6i/iNe+n16zyyh7SEeummb8NJ0Bx/Mv7dzNEaJGvrUsclDnqy1sMCWVt7DLXJC8BBt+/50bjAgdqm3TBNZ3UWjcUOobEC9K5kmEFGHDyyI2v0YhAXQlF/0S9ef6YWDIOWGGbFEKAASeOfOjVivU+DyWXKpon2pSz+xiJq6JtneIIMBThu+/eKynu5eWrlM3TUvk6tqNJBS4MQft4AgyKO/6V/VSEdvmSZdWtyLiLPSJsibXQTrBFFWBY5D2lzoGUoPFwyv4SO4eBGAvS9yDRBRiJcNOVu0clkE5KE+sgE3GLPPslw7Xl9AIMix51DuVXVPd0zpXvxWwFxZiVYZRWmQADNjqH8pSwdoXdUulS5njoHcJNDfOWlQogsKq7WfnH5E0/SmYumjkLoK1cedTEGxCKfrAyEJCDAIbXs2NTtRFiE2AKKScVwODdlH2mJkeAlnAP0yqbpAKs6u9W7jFYK6Y69BamNyCtAIv6u5Vf6BWG/WKwxTipklIAu7v9giHAg4V7NHMWwNiwl7xhjiMgxFvNQ4iUAhi79pJXwxkPLtFbmFVLKYCxdqUflOMJCSMhc8uZUoBVU+VKvbqxPZe0getm5yGlAMaNFqU2jRERENpARiw1pQDG57MUF2PMvQnxUMYQMqUAxkBnaXDPCAy36B2aeQtgXAteCnD2zO8znXTjTNgmFMC8xrw0FWkWQKgdp+ecHAHMw0EhHLaauQB2P6n5cmEFE2c2ZZoEoJ0Ao9WYrleAzLnw9vROjgDm35POCrLiqNPUDdKRAGtL7xQ5QsL6nWbuAgR2hWkvyFtTMEWDIToUYgwfEwuwaqqc3XCYhsR5+1mnKCBC42Gr2QsQOCTWIsXzdh5PUVB0iRTP23g8RWFxMhhmLiyboomRbrlw5qKa6Zkao34Qc23l9EyO0pAwc0XF9EyP06UBzDU107NAgjqCy5MgwKruZpZLZGg8iLm4Nq0AIRdJUU94tyQplixPVlkAWSotzQlEvoRcJvc4UrY0LZoEu2/5Wnz8+vLfARdK7vGtWwX0PrUQb6ksjQjmR+/mwXLZdvmfyyp7rBdLi0sk86J3aLfshwq3XJ58ITP6d2zmyYy2YUKyUyQbxk8ni7Zlpl2RMfb0D79qvKI0eB1q0xSdGs6Gu0l+0Bb5PNS2uU415thy9M20/xI3Tgo9XN1l46S4VSQDjr5L7L5jbZ3NUID7PyD1XsSXNcTmaXWOo1Qcv07hvMXZPp+bAMevW1BVNU4ChdADVT82nH5NXTuSbwxTaGzzSKGRkwAjp19NlCQq+QjQM2aHj5JGJxcBzjr9Gtp2ZbIi/Hk0gswjiS1TaX1jUgQgTr+aGMnUMhCAOv0aYqTT60Qyiw1jbf4ZNBmpRJjx7eSjQavUui1+udz8Ke1YhnH5vY0AEZKqLkWzjAlrVd4ZwqfVbUW0jQVvQcYm4RMr74lqnRnbczaCp9amM0NVY5tZOHhydUn6mEphJ/rZJHR6ff2ROvFp2goQ+oAFK98iPPb55UMfsZF4OGjbBAwIfMhKpxJDVaw4CBD4mJ2ks6OOh88GPWhJnfe7AnhL00WUR405HLWlTntdAc4HjwY8bE19/EMF8PMdUgIet5dwbsjjvLnazh+I5bkduJiwFbRN/l0i2JGb6uT/0Vn0ESDYoavpfEGfN2DE8Njdkyc9j93tpBIgzOHT/gcv70klQDOIAP6kGhD6HjwcDNUBa7GxiwbGZE8S+7lZ1SvAeto1CP5nj4ejncB+h3OQ4mE57RoEh5Ow4pGgGew3UxtdQn3WcCz+lNrkMurDhiOhOMAqHVW3As6HosaiXu00ufuxuNGo1h/2OBg5GuyJ5wBkMwoYZ65Tmf29ZmpjpZxT2RyR5cxFZTynIvt/k9pQJW+rxP61hdR2Kml8uAL7193nAuLT+Fx0+/tXpzZSy1xsBfoHU5tooPG+uPZ/PLWBRuqaiVdvern//kMuijYyPH1Fatt4zN8Qx/67m6ktY3ORZObVl/4n84kCm2m8LrQEp1h7QjKicfmtQccGvDSFWVF/woGfhRMgyxGwkfrjr7rlWJgHwWFFZCZsO/+1B6g19nl2GOmQM4auo1rjpFqiQcacx0AmaL4x1jYfuvQon7lge5wSz+4hX1qNXMmYONnilq43T5yeZqf3JlOc2jO6+Mx/SVgy6PZaXo9Gk5Wyzm3IE9oLMn2aDvlaM2olY0LzczHXuC+Rry1HrWRM6MYy5jYXmqjPen9YNtAtFcwFnvTwFq+V0UlpEUtWeF+jOzHYu3mTsWtR/v82sURxGYUuvmMm7U7Hlq5i4RYNkjJXt8yRrzHTtiejcZsimYOzIY7CpWJfofBxnR9lx1cnEcPNiFJ/3bkxa5EvrgSrbAS2dAdVlO5jdO7OHLvPJDQeGO/IFjA7OzSODlQS9mne7yVixzK3UEcXOgVndyMvih92iB1NbqmOg6gEjBqAIaIr4D6sdRtGJ6AxFvAQXQGPwMakBIb3jVdScAU8QlsTEhjepbfPI7i5h3x1NWCtwzHWAAxfVOoKeFgxEYHhBn1RqSvg8RxPRGBYWBxJXQGPlmwiAsNtKgBxdHz6sokIDJMzSYRHwMub6ZAvN0PWPBBz4vT/7eOfe/mzS9qHKxPEBBL9xbGPvUY0ExEYpk11UU5F5TWmnYjAsGzT5FrzzMct8tGKTdmTERiW5apdv2azwW6TTxZtip6MwLB87/jR/XuHB4jR5+MS3llkI86lusovS60A/ZEfoC89JYx7Fpn8jDHpRSdSuweiK1At5vPAIiNxBWZLgNTnjaUXQOIKzJYAqdLIZCOAXdr6aRQgTRqZjARIe+heDgIkzauZgwBJm8EcBKhdMOsC2B3gMoUCcPP2T68ACR+BPARIkEwqMwEqziSUnwDpjlrIRYDyNPksCsA7v2SKBaht7c64ALUnz7oAtYtnXYDaZbMuQO1Z3RkXoHbeZ2dcgFr90u/PtgAbEjzzwC13HbObBPMg+dSYlLrNJKgnqW0FAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAS839Htpkve9KCIAAAAABJRU5ErkJggg==',
    plane = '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',
    boat = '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',
    train = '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',
    obj = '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',
    fx = 'iVBORw0KGgoAAAANSUhEUgAAAgAAAAIABAMAAAAGVsnJAAAAMFBMVEXV197V197V197V197V197V197V197V197V197V197V197V197V197V197V197V197HmTeJAAAAEHRSTlMAESIzRFVmd4iZqrvM3e7/dpUBFQAAEtNJREFUeNrtnUuMnEcRgOef2bW9XltCsYMEaFdzIA4BYZOTkXjMhEuCeBhyCs8ZwgVHIKOECzHwr8jjQtCiCMwlsAMSySXBvEJyyqzEI1YObMIrJIeMeAhEbMlSeCW2d5vp+eef+f9/uv9HV3VXbaa/s93dVTt/d3VVdVWt5vF4PB6Px+PxeDwej8fj8Xg8Ho/H4/F4PB6Px8OTepN6BcQsdqlXQMzSN6hXQMzyj6hXQMzqn6lXQEzrX9QrIObUf6lXQMz6y9QrIKZ/mXoFtAQXd15DvQZSGkK8jXoNpOwRoku9BlKWhJhvU/CAEJvUayBlVYj5NgVPCPFv6jWQEgrxP+o1kHJWiEvUa6AkGAixPc+W0NAOmm9LaI9UQJd6FYQsSQXMsyV0QCpgk3oVhByVCvgL9SoI6UgF/Id6FYSsSwXMs0+oLxUwxz6h4KJUgGufEKNo3IIY0XY76+KH3M6Xw95IAWtuZ93Hx/BYjhTgODrGKBq3GinAsUvk4NNu58vhRKQAxy6RYy+5nS+H9UgBjg2BDh/LaytSwBW3s/KJxtUvRgrYaTqd9iwbH9SiGNN1OWswYOODWooV4PRgZhSNW4kV8IzLWRlF407ECnB6DjKKxq3HCnC6LTOKxm3FCnB6Dh4Tgokl1BATXO5KHTY+qL1TBXze4bQbQrzicLoclqcKcHk/k8Eoh9PlcGyqAIcfJaNgVDhVgMMI8V7Xn5yerakCHB4DywQuGDWJQ8Dlb7Ilp2ORn7svqYA1Z9PyCUWsJBXg7jYwcG556egkFeDMNBlfwTl4xvtJBTiLDtE4olXURQpXuyCNH1bFvrQCXN1Q+45/cXpW0wpwlCQw8cLRbwJhWgGObEEaJ5SKYJBWgCNH5dl4PnLP8F6RwYl5nth41lzMl8NKVgFOfpOJ7446QzfMKsDFglI/O9obYRwUmuIgPBRsJCd8hTQ8spSV34Ul8P70hL+0PmEOrVkFWL+iXped8f5q/x81t2hrVgG2b2hvmv3qvlppAMzcoplDUGJ3V3rvjPxDDXyzygj71vBW826VAmx+A40vqWYU4lyFSxhiblGg+AKG34C1bTk43lfLP7wVfaH0rIi5RYozQNJDmyDNNd/RiS957taSwyDmFoXqpdixha75muLrT7Jz7uZSA51AcyIs6pZi4Y565OF86SOev73EUCHaH0i5BUr+hjXDFEQFbGCFFBsD3Tq2bTjG0D6BLSxL5V36tfwOaYo0OJtg/SLSdUX/A7D0E8g/Bu8uewwuYKW1fzDvz2FhFxiBYAjtRbJV9+TJbzGBC2wKYyVXrc+uI8nL1sxB6GUIKbnqLfnyC/FThEnUAK/DOKUO9hQcScM/Sxc+iwaYQwSl1EH9rFrqJJetRclgLrEQwVYPvlIsvxD/sLYNgJyiGwjZZR8vI78Qv4LOoyWcTlL5r7kFd1q9r5z8QvwMOJEWQGBEvnEEmoKl5beoAfPQ2OiNYxsy98fKyy/Eo5b2AfPgKDS9rq6xRXU82zSfKwfz8Diw1sPCd6vJL8SLdiL4/Wj06gkSsFoPx5Ve0Hyu3GU6Wx7GKTKQWg/109XFlzzWNJsvD+MkqRNmepMcf8JMfiHO32E0YR7GaXKh/G8mpuDh+0zFl5y7wWDKXAZyWAOLZnSAVs8rqZ8cQOQXYvtMs/pi8zBNlR3JUfWhQXCj8a9/yvnSTqtStOSY1aNw44SGZpX/Exz/IVx8yYvlw1fFGB5n1feO4MZHcMRHVoGhRTe+RayV/feo4kvO39OsvGglhk9m9kfL6JX711fdgvDtz6jg3usrL1vFwOjR1PgSUeoKcfiLL+CLL9l+CONQ3DBybLSiJZTYPY88UOj2M2fnqbKxbD0do9cJp6IFlCgFz14BR41e6VWp9sH8EzDz7/ejJZS8RV71GcaboFGEJ4irfZQ9jvkeg2YFFBbidbRL/xdUFZxHtAWNSmhMHOpVTKjgRo6msFkRlf3xWnrV5roJYS+4cA+yg9SkjM7BeDVVU+X4XYdrtdDgMjx56V79BOXmEDErpdWJF2TywpOVS6xmlvAIq/di6hR9smkyWyEmKa/9eE2GDw75uMVrRknPwcS8Ny2AyiYwUjMqqbkwXVfbcFYmoTGJwcMHjII3QaXg6M8tvmgyePqyf7qynvnEFcLjj5rPYoXEK0fI+8bSGuAmf/KNF+hdC3mKjCnhdHGgRCnqJCljEsltsFfXDdI0OXMG0+UBy3CRJkoag1ny6B1FCvgFzppRSSV4d4GDkSVLA9ifXCE0ZZwqXR5CqtgB+PUgyYMJGK3kEsEPXAmezEA5lVwjvE+w80dTYFKHN7z8iuNnc3DSFW8Q6t24fDiJQSO9SvhfyeXTWQwy1Q4Q3o6FavmpK9vo2J9eZg99RMSRrZApe4bwdMp1AQUgJ9LrxHhF77yEBoiM9Y5RkFRZRGUNYWArZH6vKI/IVWV0uH4B2apXKI/IW7MKYFDlUs3M9a2LMChJKS1DZtaKsVKSYmqG2Kn8F2ZH5WoFzZyCSB8rTUFFI2Z8WCiFuWlKahoxc2KhnINERVUNaGTlR6oCndkE+G4BCqMN5ddKU1jZgOVZBaCUlSMqrV2do7MKQPlrobtZbHFqVgFwv6iknxySQbFzHYpwJk5Z6k5ySCa9nxTM2qxYVitRi42qKCNZXYyRiZqsVEXpvkM5Boja7FRFcQhgHdo0jZaqojgEsI6BcDogXzswfVjF4BxaNM3WKqI6BLCOAaJ2e9VQum+RbgNEDRercUCtgE2MsYlablajpVYATgyDpulqNTQpTTjd2mja7lYi67eJwfHf0DReroTdSD6frkdaFN6QCJRzi6b5eiVaOgWg7IKTi1YXYzQraNM6Ubat2MriGxQKtKnNpo+n0ozPQb6nYE5aaxdj/CplGUjQ2IGSTYzx+bR/1NDRKwDFiTeODSBkHVmir1cAyo2YTwdUNYqo2BSM+0vV+lSu0aTzRfQQJhi/SG0jDGWFVp4CMEyh6JjFOVJtkPvECyU60kfbTmyQuwXgbAJ8OqGryN0CcDaBjhyIbVgsdwvA2QQgxXrt089XAManCyvXbJmFfPlRTi9gwW675FwEIjbhc4xuW134OFZQBsWSIATIDAt8OkHnD52C4BmVk3BNkNtXJD/Kx3uWQRt0Da1iBSAchCHfyHCJ0kcIriyU7kVW0ERF08Bjmjj9q2ygfd2Z5K/gaZbZ2kH9MgqAG4NYPezQKfUFIHwDRhVOXTDzSkINeAMzqnDqgGIrKAJsxAQXefqDClwBU3rQmfo8/UFhWQWArZh1lv6gwpvwFGiiwCmcnENklOmhaqDunBbHJ9Pq1+1qoC9+Vzkagm8oL78QP4bNZVDh1D4bVRQAvM0uMTQEFQ+b84BJYFDh1DoF5c6ywM4xgwqntinhCkqzRr1iZCr+ABiHtsyo/APgeqE1ZaO6AsANmTnx+uryC/E96lXjUTcoAz80B5vU60bjAybyC/F76nVjUVz1Vg3HWrgmBBtm8g/3QZZ+ncq801R+nuWAK2P6AUheDR9BvUThbz2XmtTrB/MJiPxC/IF6/VDeDJNfiO9TSwBjzwCqgB2+7z9LsNCHyi/E5Ta1FObUN+DyD62BJrUcppTrfVEMw+4YpQg+hyO/EH/cnRr4LJb8Qvx6F2ogQJR/N2oAV/7d9xXUv4wrvxB/alLLVIVG5T54xfyTZdKHmqtBFyAdlz9MLVdZrjVyARZz5XZqyUoRfNRao/idH+yCrbDxdVviS55rU8tXxLV9m/Kz/wzqt1n7+cfsPNikllLPa5H6oufz4q3UcmqwuPulYfojOOLkzx/B8EfQOO3ozx+x8xgvuzC4yZLto+fK3YxsgiOPuBZf8vynqeUec/g+p7/+BOc43A4atw2IxB+y89D1xOLXTzr/+NNsn6HcDeu3/IZWfMmFbzWJxA9ueoJa+Ijz91CogI34EvcqqN/CSHyJWxWwE19y4YwrFVx1ksHWp+LCGReH4qGTL1ALqmf72zdYFv/wnQNqIfPZefxmi+IfeYDK6K3CU/buykce3g0KeN6ms+CN8/0JSOZ8E5TM+TEo4WkI3dt0JD5LFVxwfhsIOKnAvfisVEAjfqQCBtshnfiS+kfIXWKU4kvm3CkqmXO3uGTOAyM1HxqrzX1wVDLn4fGaT5AYcvV8p8jUnPwI+P75I+Y8Ta7GMFHSeUEVbqmyBCV1rCVL32GyGoqiSouc0uVJympxejCxQlJYDf/JzLNNw6UQldbDfjT1pPHVp0PUbIPNszm68ppMHk7SFVjl8XQ2GNC1GmDxeJq0yDKH5/O0ZbYZFFAgLrSOUEKjC1vBAeJS++RFVI5SN52iLqND3m6DupBSSN5whbiUFoOWO6TF1Dg0XSItp8ei7RZlQcVRWxPyYlSEJTVHXS16CAOBICyquiJHegZhIBh0ZXVHjW0Y9N3aqC4/TmHlUA7FoPMaWWntkRlGbQhIiIqr8+lCTVRen1EfcqcNFiYw6kTvtMXGhHGT202c0WBUuhVibVutaDgWbYdcttmZEEbDMTgH3TZamtCPxuPRe81hq62YRjwg9X1whMNmazGTFpfk98ERYVn50T7ZSafzTawRQbhruBgz6fHJ4DpUc9hyc8JGPCSTljWumq7GBBNXFIfbQM1d213FfDx2QVeNl2MOTgd9Gm1QEI5ab8d0poMS5clkcdR8PSZheyL0tEehhDmMt9TF5LBMWjC2ihWAd3NbSQ5L7xkeUcIxhJfOECaHZXEhLGML4VlB9VRAaqeJNS6MU0UKwOsZvZwemEkn3gNqsadsok0Vpgdm8g0U3onbWDM1siFZtJFh9PPlxzMD35od+rdoQ4No5SsA7RAMZjSN5meDUeAU6GHNo4jH8mhi2phdWBIs512g8MJf4vETyI0PoIUxlU74n2CNDqKVpwCsLaChvHRcYeEczt0EekiTfFI9/N+RhgeRawkg/Ymu041/P874MPp6+ZGsgMWBboJtDrfijl4BOH6bvCR9Dt0Lc64DmxjjN/LPGfqNcI9+dV2E4RcK4vCX2giTgAi0iaMYvoCr+/nyD7+CT8FngaHNlkHIi3n7oEj+oZ7vgs8DoqVbGdgMqp8uFl/yZBNBDHOWdeuCOm2Oly5vd97oJT4Wi7plwQ7pw/eVFV9yzkX1UQ06zyhoDzxUtd4tZSE2zS4I2AMPnawo/kjhZCpoqRdkvAcaiT9SwYM0KtDYgptmo4HqnW8/9B5U0cqhiZEaRUXB9c53LNYi11FXrtksdgMv+E6gAPWN2PQuDPwEbNciV6IMkJkHxXbdJqhOGoWkh+6yY1DtF+yBhjx0Z8W9gLQirdIl0AUOuntMYfUxgBDAP94vK/5l0stQTRkdwYiJNMpeh8n9YopjACczYlc4RGrKYwDpjUAJlxiHetQKnwhWCgt/p6hEcRtAy49k7xaXKILkeAvLDYzwkF+RMoqZy8o8NDZiximEWvTudToFsAiOjph5O4H7qIVzeDxiJbs23FxezgkSETNPiZErnjFOkYmYuQ51ccdnnCQVkb0Ooecys02Ti8l8pOgvOtgmSsZkzkH80q9cU2VjMucg/tPObLL0Tht9ChCr6eVZqH8dpmdgki4/IeMW7OHPwPPBxITMfdDCy06eT2YmZO6DNmy01DfA7QvIJAlYqXnI8dlcgpSpZqXYFceHkwlSflG8t2JJGD6dTdBKKsBOoZ/OdAImj6eTOPhCE4kYm1YmAJEyBHpWpuBXQCFJ6kLctTIFuxIaKVKGgCVXzUY8PpMiKmkGU/m3LU3BrIxOhoQhYKvmJbNCShnCqQJs2anMSmllaE0VYKveH69ialkShoA1Q70fjc+jnF6WhCHQszVHaPcTg+HCTGnZ/cRgJF5Qtm3Nwamo6gwu7DRGZXUV9GMF2NujGBVWVjAJDdjrB8entLaKTqwAi5d1NsXVVRyLFfCSvTlCvqdgotyfxWJ/XBosKJlYQj17czBpsaHGxVWFR5MVDRNLqG1vDh5tdjTElpDNU4pFoyUtDu5qHFpt6Vm3bQfVWDRb0zMODtkJC40J+ZoBbi6r5A0X8xj7hKwe0+QtN/PYb90Oom+6mouL2zpx2918xgF8q6F72sbLBYyzeJo25yBtvV3IQMpvN3eBsvl6MS7cFX2eQYEIF+6KdauGJhAX7ooOw+yYCaP3k5btlBbPqEjEKG6xaXeOVQtpyGiMHs5YtlOWuSUJJ3Hhr1niawiOnWJtu3Ms8ssRnSKdYrbTuOuWx4exxTKJ1SEbTDPYnMHaYeUC1g4rF6xaeS61i2DtsHIBa4eVC/byDdy5YYFt/o4j6hfZvedzzNZ8G4JDU3C+DcGhKTjfhuDQFJxvQ7BWO2YxRW5XcJBJP1wyWHvsXLBvjXoFxLD22LmAt8fO4/F4PB6Px+PxeDwej8fj8Xg8Ho/H4/F4PB6Px+PxeDwej8fj8Xg8Hs+rkP8Dyq0xbu8r088AAAAASUVORK5CYII=',
    ui = 'iVBORw0KGgoAAAANSUhEUgAAAgAAAAIABAMAAAAGVsnJAAAAMFBMVEXV197V197V197V197V197V197V197V197V197V197V197V197V197V197V197V197HmTeJAAAAEHRSTlMAESIzRFVmd4iZqrvM3e7/dpUBFQAAC29JREFUeNrtnU9vHEUaxmecrCEkB8gZJHPginLjgnaaTwCID2DDF3AEJ4TEROJOVoL9c9rksHsDwoGF4xghsSsukBtCCpZygYAgEiFk49gzy9jzp7v6re63qt52zeN9frf0zFS99fP4nfLTnZ5ejxBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEEEIIIYQQQgghhBBCCCGEkJNI/zE4HrVb/FOvv3fj25/B+OnGF399yUTCM+/fnqDyzWvJy197I/ci0vj3RuL6/557BancSjLQfzN3/el8l9IIns1dvQWfxa9/Hbf9lRhvRQsY5q7dhnux638od+VWXIwUsJ27cCt+i1v/qRPRAaaML0QJeDx33XZ8GiVgmLtsO6La4NqJ+Q34/XdgI0LAw7mrtuRShICncxdtyc0IAcPcRVsS0wS+zF20Jfvh6z+Vu2ZbwncCJ2YffET4bviR3CXbcjVYwBO5S7blerCAQe6SbbkTLGAzd8m23A0WMMxdsi3hG4EruUu25X6wgGu5S7ZlL1hAfSNYPfWke2RlCN8K7rpDjJ8sn3o8f1vzyOpwEHp2oL/rDjGuDNG/rXlkdaCAYAG1ZWALGFMABVAABVAABVAABVAABVAABVAABVAABVAABVBAqADoWNxAAPaJEQsB0FAABVAABVAABVAABVAABVAABVAABVAABVAABVAABVAABVAABVCAWoD9De+6xVpA9QTo6uOeok0XYHeDxmMhuX4KoAAKoAAKoAAKoAAKoAAKoAAKoAAKoAAKoIBO6uwMCqAACqAACqAACqAACqAACqAACqAAClh1Af2/WA8PJqA3+vqC7YBoAoaTvRdMB0QT8Pxksv+K5YBoAqbf6jR+x3BANAHnDif5l90kaALOHM2S+i3BS9AErM+muVUYDYgm4PR8ngcv2wyIJmA53cFbxgNiCOiNllP902I8OAGXS3N9vpE+HpyA7fJkt9L3xXACBpXZHryYOh6cAOe73fZfTRwPTsDZiTPfu2njwQmof8ftx0kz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',
    snd = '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',
    txd = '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',
    other = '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',
    -- значки страницы настроек, 72x72
    set_off = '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',
    set_dev = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAOxSURBVHhe7dvPq01RFAfwh5DfReRXlLF/ABkwUaIMpCgpkTAyMDBiQIn8KCmZMDGiZC4TExPl12oVWSHKz/wmDOir0+udtdY+99z7zr1n7/PO4DP53n12e3/r3XvfPfsMEctQK8wErTwTtPJM0AATMjrviQkStJJYDhHLdWK5RyxPMw+I5QaxHCaWtcQyy7m2IxMkYiKx7CGW+8Tyt4RfxLLcmacjEyRgHbE8dEoI+Uwsq5x5SjFB5PDnogsognJWOPOUZoKInXIKKDLqcsAEkTriFFCkknLABBHCe44uoEhl5YAJIjOFWJ45JYRUWg6YIDIHnBJCPlZdDpggIpOIRZwiQrY7c3RjLrFM17keFJM1TgkhP4hljjNHWQuJ5QmxbNav6YExOe4UEfKbWJY6c5SBcjib55x+XQ+OyS2niCKnnTk6GVkO3NFj9AWxGEcsj50SOjnozBWiy4FX2Sfn8Dh9USymEctrp4AyypTklQOfiGX2yLH6wljMJJZ3zgbKKiopVA7gq0ISBY3PftPRG+iGV1JROfBGf9TrCWJy29lAt44Ry/zsfWV1h3Lgrl6HXlRMTjob6AX+/Xjp5J7Leh16UTHp5t+MqmzT69CLisUGYvnqbKCfvug3aNALiwHK+eNsoN/OOmuJrqC6yvlGLIuc9URVUF3lwD5nPf+ZoCZ1lnPVWc8wE9SgznJuZvfY9JqGmWDA6iznWvajnF5TjgkGqK5y8HGO71h6PS4TDEgd5eAb9QViWeasJ8gEA1B1OeeJ5VJ2WAG/APzM7sW/J5ZHxHKFWHYSywJnLR2ZoM+qLueEmh8/kywmliW9nubQTNBH/S6nL0zQJ0mWAybog2TLARNULOlywAQVSr4cMEFFGlEOmKACjSkHTDBKjSoHTDAKjSsHTNCjRpYDJuhBY8sBE3Sp0eWACbrQ+HLABCWNiXLABCWMmXLABB2MqXLABAVwxHZMlQMmCMB5He/RozNZcThactF5PSSJcsAEAXicSG8ST97ocbi/rcdpyZQDJgjYqzb5PXAuGUdxi/4MkyoHTBCwX20Uhx2nOuPmZXcUdDFJlgMmCNjobHiTM26XMy7ZcsAEATOI5a3aNA48rs9u304mli3ZzbnGlAMmKICHaPXm4TmxvHDy5MsBE3SADesSQpIvB0xQQpmS8CCKvi5JJigJpyM+OMXg8YHdzvhkmaAL+EjfkR3WPkosW71ToqkzQSvPBK08E7TyTNDKM0ErzwStPBO08kzQyjNBK+8fjde39dMKVZsAAAAASUVORK5CYII=',
    set_reset = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAX+SURBVHhe7dtXiCxFFAbga84BxfRgelFUMGFEjJhzeFCMiCiIKBgQ1AcRxAAqYgYRIyjmiAoimB8MoHI8YjhgDqigD2ZUfqgdqs/5u6d6pmdmd+2Hj3v5d05XTe9Od3VVzRJRW9KrF4JeVQh6VSHoVYWgVxWCXlUIelUhELWlSPa/FQJRW0nUbha1PcnPJmEVUdtQ1LYStZ2TbURtE1Fbjbx+qkKQfCRq/4raQ6K2Lfn5qPDXuZ2onSVqd4ram6L2jaj9ntrL/Slq34nau6J2v6idm07e8uS4ExOC5OGso/+I2r2itiV5XSn8RVwhakJORFufitoNorYraadzIUjQAd+xP0TtVlHbjLy+zn6i9iw5VldeFLUjSbudCUFyIenMnN9E7dp03fB1c7YXtadJ7aS8Imq7k36MLQTJ8aQT3s+idpWorZPVLStqV4raX+T103BL1xf2ECR7kcbrfC9ql6Rrwuvk59P2QbqY+/c0khAkm6eLs298ocBd8QTyvloLQbJ2+gj5hhea88h7ayUECa4lRhrs0t+i9p6o3S1qF4vaqaJ2eHJKulHcIWpvidqvpL7U+eT9FQtB5g3S2LhwB3xN1M5OH2PfZp2NRO20dFv3xyyBm44/ZpEQZB4hDY3rRtJOW7uJ2pPk2E1wVx1pYBmCDBssjgsdfVnUDiTttXWMqH1B2qjzmaitQY7TKASZpsFiF/BRO3rM2YP1RO0Jcuw695BjNApBpmSwOI6v03VladJ2W/jo+uPX2ZfU1wpBps1gsY0vRe0cUVuBtDmOm0hbzPttfikhyHQ9WMS46rI0xvJtdeUx0i5zHKmlQpDparCIC/NtorYxaaNreA7DdIjvg4fxV9G1LwSZLgaLmHDbmhx7kvYm/WDwOl8bhMAZdbD4gqjtQY43LfjF+D55mAT0dUEInLaDxXcmPYFVaIv0KOP7l/tJ1FYntRUhcEoHi5+I2hmln+speYr00xs6YA2BM2ywiLmgi0RtVVI7a0eR/nqYJ/d1FSFw6gaLc9OuGMn6mvkCd7QfSd9zePj1dRUhcNhg8a6WE/ez9Bzpfw7Pco3LSCFwMFicOxieoHchr5nPLicnJYeVmqbFh6EnaP10yz6E/GwhOImcFA8rML5uIARO8TPLPLUPOSHe/qRuIASLzI7khHiN47YQLDIlJ+gIUjcQgkWG3YW9g0ndQAgWmbpxXG4nUjcQgkKt53Zn5FJyQnKYitmU1A2EYAgsxGFG7of07wXkNfPJsOcx7E3ChjFfNxCCGngIfZA0AMj96+cD7FzDs6Lvbw4rLL6uIgQ1MEXpD547ltTMGp7UfT+960hdRQhq5DvOGEys+ZpZe4D002u8xUMIagx76IMdSN2sYAMo2/eY+0XU1iK1FSGocT1pwHue1M0KNj34/nmPkrogBDWwM9U3wGBnhq+dNvwllyxXHUpqgxA0eJU04mG1dE1SOy3LpeGH75eHKWKs2vj6IAQNcMZ9Q8wzpHZaSj5acDqppUIwROkyEDZT+tpJwz5J3w8GC4uNs4i5EAyBzZG+wTpd7AUqVXpyADtKfH2tEBQo3SQAGD9N8pqEDRC3k3brYNrYH6NRCApgCP8habzOx6J2EDnOuPDXjP2Lvr06eH7cgBynUQgK4baPL5v4TjTByLaLL8ZgRQWbIUpu5bkDyLGGCkELw57PGLwp7AjD9rk222CwxoWFg/sKRsgMvinkj1kkBC1hi63vTCn8yeMRBqubWH3Ab3ju+2KYbMdkF+ZzMGWB8ZWvL3U16XexEIwAc0K+U/PFWCcHQjCik0e4Jk3ayB+rXAjGgP3LuGP5jk7bt6J2GOnfSEIwJox58FVL3+lpeXzYUnJbIegIllLajFHGhXFZ8cbMNkLQIcxjnyhqb5M31BV8B/ZMUVuRtN+JEEwI1r+xJxDfYvZvsi1sncMjDKZLlyFtdSoEE4b1NEym46uc2DXy+ZCBH+6MX4naS6J2TTop65LjTkwIpgwfDVxUMQuIgeLc98Xwf6x4Ym55ZVI3NSHoVYWgVxWCXlUIelUh6FWFoFf1H4W7z9RFm+/CAAAAAElFTkSuQmCC',
    flag_ru = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAALNSURBVHhe7ZvLThNRHIeP0cQNa2TpxgWiIgntzJkpBdQIPgAhSrCgrjTEuDORt+AJTHwHV0IUhBIhkgjptHa4eAkOSluYmc6t9phTbkMLOStdOL8v+TLJ5N/FfPmfZBZTQgAAAAAAAADg38IYOxcRz9Q/+4kYhtHk+/5j1/Nf22UvY9le3rLd/1wvb5e9rOdVJl3Xf24YVkt9lxq7u+VkEFRybJ9qxDzADyqGaXqD9XESvl9x+YBlu5H2IFbJLA/V4jDGmizb/cJvmpbT8IOoaVouq/xmzHF8x3Gci8S0nSfYnOPySLUmljtBLMt9g0CNVqv8RLk6sWwnx89d/UDU9YMqv5YIr4RAje4HKhD+LoBAjSKQQAQSiEACEUggAgk8DOS6ns5fFD3PhyE5juMVSaFU1speJdgu2jDkrh0E2yVni9wYm8/cerbk946lPXjkzaeLfu/YvEFa777V21IfWOvQNAx5eTjNWu+9K5L21HS+4+ECa0/NwJDXR+f5tYBAp4hAAhFIIAIJRCCBCCQQgQQikEAEEohAAhFI4GGgttSsfu3RR3ZlZA6GvPpggbWNzBZJ7P6UFh+dCzqHJ2HIWGom6Bye2iJptS+zlLzjp9XbHjxyMdHvp9U+g+jxuL5JZbYqxWHIb7LE9HisSDSJ5jeUBNNkBYZcpSrTJFpAoFNEIIEIJBCBBCKQQAQSeBgog0Anuh+oRDRJef9dTTYMRN31vaX5SrISHd/u6mGZE4aiKm/xs6ubb9ArokvShc9U3eHHDJH21Kla26AVSjtqX9trkjL4I5Gs3YxyJP7sPE4h2cM+xZQXx/6vkZGUkQ0lYf7q6mZ8m/hglOTLwY/VupKoZiQ6fizOASuSdGmNKhOrVM1mZWVHk6gZBXMy3c3L6vqakni5LMvx+i4NsIGBs3lKm5djsZYouElpc66//3x9BwAAAAAAAAD4S/wBTM3LH+QHarEAAAAASUVORK5CYII=',
    flag_en = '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',
    set_dir = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAL4SURBVHhe7dpNqA5RGAfw6ztCvrbKRnYsZUcpYYWiZMtOWZEVsWUrZWMnS3sL6YbCwuJ0ShwhwoJ8rJToqbOY8/z/M+99Z+a+5pmexa9b/zl3puffvO95v+ZCTHOuHgSuBIErQeBKELgSBK4EgStB4EoQuBIErgSBK0HgShAQa0JMG3sg59HnHjwIKg6EmB6EmD6GmL724EOI6XGI6Ti51mBBkO0PMf1dRCfJNQcJguwRGapPr0NMK8l1BweC/FzxhQzVp5+WC9oUYvpGhurTnxDTeXLtwYEg7zjypKqHWgxSkt7t+tZp94Qgn3RWBQm5W/WO16dOuycE/6GgWZp694Rg5AWlaTcHCEZe0I+8CemZa0Ew8oJkLplPz1wLAi/IC/KCGnhBE/yaZUHydqH6gswC2eY3kJlrQTBFQSfyWkuknCVk5loQ5BNNKugp+b9RgmCBBR0m/zdKECygIHb37AsxXRqJCyGmFV0KYnfPC7LOqifV5yk96KSC2N2zi6yz7Gh1Pj1sU0GyrR8i66+RtVZ9DjGtbluQfLC1Vq2Vjw7ekrVW3dB96HKaCpJMv8g6SNZZtlv3ocuZVJAcq669Q9ZZFUgXnQranD+A0uusuki66FTQGbLGqt8hpm2ki04FPSRrrLpPeuhU0I687es1Vp0iPXQq6Ao5bpXMtZ700KqgdXnNS3Lcqtukg9YFLQ0x7SHHLNtLOmhdkBy/SY5Z9SrEtIx00KqgTyGmrfmvPmbVVTJ/64Lkeecsya2SXVh2Yz1/64LehZiekdyqeTI7gKChoLE5TWYHEOSCvpMTjon8BFDeS+rZAQQhpuX5+yN90jG5S+amIMiOhJje5IeaGNsdJZ9j6ZkpCCpW5YebvAy/RS5i1ftpfkQFASEvpOSk+kJWXScz1oKAOEYuYpl8C6NnrAUBcY9cxKrnZL5GECjbyUUsO0dmbASBsjO/X7k8ElvIjI0gcCUIXAkCV4LAlSBwJQhcCQJXgsCVIHAlCFwJAleCwJX+AbfLKBT/Msc0AAAAAElFTkSuQmCC',
    set_key = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAUySURBVHhe7ZpHqCxFFIYfBszpmVAXBgQD7y3M4EJFFy4EXSgoLkTMCdw8MW1E0Y0iGDCBiIILRTBsFEVFzApiOhYYDiIqKmbMmV/6DKf+Ot396nLnKdO1+OBOzXenq/7prjpdPSsk6YpGP0VDI6doaOQUDY2coqGRUzQ0coqGRk7R0MgpGho5RUMjp2ho5BQNjZyioZFTNDRyioZGTtFArC9Jt5ak2ywoGNsGwbhHAzpNkj4mST+QpF9J0q8XFIxNJelTkvSCKCwOZktJ+rgk/XuivCxJd+4LaD1J+mTwT1PjDUm6aRTQqYE8VS6LAsJ1yOJUke6KmgWEyenDQJwq33Yr3CwgvMCMzqLnJ1oBfgycPnfIr3Ejf7lcD1yUAbOA8AKNLBrXSdJdqIbAbH9J4F4buOZfLEn/XKI71I8aN+ozUxUQUsfy7+crzxfO/V2Sbh84BgpPOw7c7QLH2FCSfuM++2c77QPYHevzZ8E4PVUB4dLbKjiIgQnN3D8k6a6BY+woSX/oXHzjeweOgWN+6T77U0m6ceABBOf7j7/7wsTkiwKYx+mpCmgm9/C0czHofQPHWEWffUTgGDvRnPFW4Bjcf4Q5q2UIBOS/1IiqgMbOoHvJPzhwjCPJPSlwjN1pXnkicAzu/3u2TPfwQjBOT1VAuCQ2Dw5i3ED+IYFjnEAu7n/YMfaggO4LHANzkO//u4HjWdaAwKWSdGXnefaSpO+Qe48k3SFwsYI8Su5LknS3wN1Wkl5P7seSdL/ABad385+5mNCPCzxweFfn8Bg91QEBrBJwPL8FHvg+cG1yZjAYdvsG8Ffg+tWLYRewEwGvOqApsaSAcAr703iRqQ4IVeme3cS5TzcRHypJzw1O8dcl6bGd4zlRkr5PLgq2UwL3GEn6DLm/SNKLuuN69yhJenfQ5xsl6WHk4vWVa/FFVwU0VpXeSf7RgWOcQ+7lgWMcSO6DgWNsIkm/cy6WeXY8rwXj9FQFNFYH3UL+AYFjnEkuVh92jIPIvTlwDPTP32w/HzieZV3mZ3IPt5E/VAedTS5es2Pgc7yL47BjcP9RPrDjwfs8Tk9VQGNnEAc0VElzQGcFjsEB3Ro4Bvf/xcDxLGtAtZX00CWGCdm7ZwSOsZrcoTMIN7H+EnslcDzPBeP0VAUEUElv1m1XcMeeJfeqoEPG7eQ+NHDPdD65qNj77tCxOv3qXBSqfTfN2CP6JBijpzoggDtkbBOgozhFAS/bBlYJc4w3Aw/4zzNeDTzwUeCCaKcQ5Qd74PPAZZYU0JRYUkBjxdUiUR0QKmlU0biucb0fL0nPk6R3dFun3sUpfEW3Yq0L1nRPRLnPeAh6Ibl4jXmPXaYqoLFK+n7yTw6ceYPtFb9bgK2R4jm7g7domKqAxuogVLje3z9w5s0WtMyjUmbHg0qbx+mpCmgm98CF4lAlPS+4/1it2PHgfR5nOOa+A3jGziAOaKiSnhfc//9VJX0T+f/FJYYi1l9iYwHNrZLmA4GHyR26v5oXeAKCx8zWB6ykfQsLKndsh/AYPdUBAVTSb3cbWQ90l9YjgYcz7q7u/XUBbl/wFIP7gY07dsHYBA2KgPDYBGU8i1MFm29ZQGDsupwSOCP/raN8QHiIx+JUucZy8QFttBZ7tVMAPySb1X0+IICnn1MOCatb9osTDghgEww/YkRQi/wbaQ9W56ujDTkOh1nkX9kbRSg1AU2eoqGRUzQ0coqGRk7R0MgpGho5RUMjp2ho5BQNjZyioZFTNDRyioZGTtHQyCkaGjn/AOvLBWlZLQbQAAAAAElFTkSuQmCC',
    set_gun = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAATDSURBVHhe7ZpJqB5FEMejxiUqJopCcD2IGHdREEPcDoLiguhJUcSLccPtIB4kcYGcIm5xxZt68CKKiB7cUQ/ihpqixGAJbgQDgvu+8IduqK6qzvd9zpvHTF4ffvC+/1T3TNWb6qmumUXEsqhRxwmNEic0SpzQKHFCo8QJjRInNEqc0ChxQqPECY0SJzRKnNAocUKjxAmNEicEnEwsDxLLAwr8Xk8sOwX2Y2BF4M+hgd1UAbqRWP6tsDqwHwPPBL6cEdhNFaArg8kyn4/wLjo28AOcFthOFSDcJXYyzVXBmCET3T3g1MA2DNCTxPJB4n1i+TKYTPNzsstjhsyHwfVnNik/XieWPaIAIV2+DQYvNP4glr2iAO1NLN8HAxYa3xHLnlGADiGWv4MBmi+I5TxiOZdYLkoplo9hvTqHWM4klo+Ufl/SzyaWx4I5h0Y1QCsDY8taZQ+ns/6G0pcSyw9J/zHnc+KtYM6hUQ0Q7gxrrEFuHqTs31THLlH6bUrHHZP1k4I5h0g1QFcExppnle3RSsfCvlvSd0z1UT62So15PJhziFQDdGtgrMEakm2xrmT9HqVjbco6HqtZ34dYfgrmHCLVAGFPYo0z2tkdiGVL0n8hluXq2HNqDBbxrF8bzDlUqgF6KjDOvJacvJ5YHlX6N0m/gVhuSesUdDwN70g6+CyYc6hUA6QX3YUMnrwuQNsRyyeB8bbMb8TyawCyYpkNEGqXnB4LgX+I5RRi2Y9Y9jfsSyzb2wDtkuqgC4jlfGK5PG1cJ1XWYwUB0jVdiBMCEOVtdX+GzqL1d+YAgYeCybuAVH43lQhZ+5RY3iGW9xSwgabrpz/VMW07Kxh/YOBrgRMq4HFtnexCrshxkVlDgWnPCxYTy1fK7u3ApjecUOH5wMkuXJ3mRaCydnNwXnBEWi+y3YbApjecEIAqWadCV7Do5zcIut9duzMuNuMvDWx6wwkBk3rSQP+HJ7FRzb0rsXysjqGPZM9/lxl/ZGDTG04IeDlw8mFiOYFYTiSW49OiZ21q3G3mRx2S92+oYO37qVfU2K+JZefgGnvDCYYDiOX3wMnDlc3uqjk2DeH7J2I5KqXc6UpDbbZZjX0hGNcrTjBcFziIlNA206RgBptA3V2cxHFm/O2BTa84wRBtXtEt1DYvBjY1ngjOsTUeMePR4rU2veIExcHE8lfg5DHKBnsWbPisTY2n04vGayaAMsAuzigQkfL2OnvFCYqbAgfxpkLbTGrRziV4+qHjYK+zV5ygQIlvL7JLenXlsuAae8cJicMqtU2X9Pq/4AmpXzXNK05IrAkutEt6oVSA/YUzgH72WekfYa9v3nBCInrJ3yW9Xg3OMQqckNLIOgjwHizboPqdJb3wZLLnGQVOIJZ1gYNd02ti32WoWAF92Khxb9PrpcCmxmjTC1gBG1DrINA76FmfXrn3M0qscGfgoO3TbO2bRQvSa96r37lE/0BrUwIn0WLAW1V8lgZm+QINrQp30jGhf+B7aOtgV0adXkD/uD9wsAujTy+Q/1iSunnWyS6gVeJOODbyH/j46d7USp0rap3DUeGERokTGiVOaJQ4oVHihEaJExolTmiUOKFR4oRGiRMaJU5olDihUeKERokTGiX/AcSuXgaOraAfAAAAAElFTkSuQmCC',
    set_pc = 'iVBORw0KGgoAAAANSUhEUgAAAEgAAABICAYAAABV7bNHAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAPLSURBVHhe7Zo7q9VQEIWvb3zgqxLFwkZFbCxEsbEVK21t9ScI4n/Qn2BhISLYCqJgZ6EgiDB3EGF8FBa+FV/4ZkFyOHv27Ox9kpwYuFN8cO6cSdbKusne2TlZIJYFJ01UcEKighMSFZyQqOCERAUnJCo4IVHBCYkKTkhUcEKighMSFZyQqFCxnFg2E8uWEQAfKwyPTczqP6mhC9uJ5RKxPCaWt8TybgTAxxNiuUose/UB9OQ/qaF3/oxY/o6Y98SyzwimT/+BxrTAZaN5jNwywunb/0Sj3jmuvz7SH4IPxLJRhdO3/4lGLYBBCteibgRfjWt2CL4YXgAuga0qoCb/bZho1AIYyS2BC8Sywxj1hwBjyjli+a08wSe+nw4If1v+caA6eA169HYTjSYB/Af1qTw0q4wDKAkIoZ6qzgIdvAY9x4nlu6WREgCY+jYZpofEunRKAsLn1cb+UuAfgeONNFICKSNDU+pL9+HzGmN/KdC7pAL6RSzHqnoJh6vJKNJICaSMDE2pL6vvT1Ur4WdKo0nAMjI0pb6svi4smYDmOs1bRoam1JfuG2Sat4wMTakv3YfPPs039OGzT/MNfT7NF/T5NJ/p64IHlMEDyuABZfCAMnhAGTygDEUBjeGJouVrNAF9JpYNhukhwRpJ+xpNQOB84Yp4Xpyulg2m+aEDsp6LgJJnKvOgyY/+XWzuAa0klhdG4xj5aIyNcw8IXDcax8hdYln2PwLaXf0mrZvHxA9iOaTCmSUgTDxA1zVmQGA/sdwgltfGmJADYwMeMWixafB9mzHtDbHcIZYjRjglAd0klqPEsq0Cz3+uGX012JcZUA1+cq5nklJ2NQysNfgefXrbHHrM0aAnFdBto7/mitEPsgG1YX2DyWlh9Oltu5IKCGfsAaO/Bi9mTD+sn2tAKZOmcM+ktHEPddDor9mTGJOWTEDgotFfc9boD3zqDbrQZDIS7pkm7efEss7YBjw0+gOfeoMujHEMqsE7h7iNqft3dp3FcljvIHeZxbA/rTELuYDAN2K5Tyz3qrtx/f00rQPCvcSDxDvIXe6DsL9HxHLC0CyhJKBZaBUQ3l5fNHbWJ6+IZa2hnQMHkzt7Z2GyINZCTcBE7tTsyidjpV5C34vtyYJYCzUxREDYf5uAQJ+L7cmCWIs0gf+SGDvrEwTU9ilmX4vtYEGsRXKcJJanxiDbBy+J5YyhOQtdFtvmglgLlIBXRfQ03Qd93h+1WWybC+Ko4IREBSckKjghUcEJiQpOSFRwQqKCExIVnJCo4IREBSckKjghUcEJ+QcrJcBvdTdfJwAAAABJRU5ErkJggg==',
}
Lite.sort = { bike = 'bike', bmx = 'bike', quad = 'bike', heli = 'heli', plane = 'plane', boat = 'boat', train = 'train' }

function Lite.paint(draw, kind, name, x, y, w, h)
    local key = kind == 'weap' and Lite.pics[name] ~= false and name or kind == 'veh' and (Lite.sort[DB.sort[name]] or 'car') or Lite.png[kind] and kind or 'other'
    local pic = Lite.pics[key]
    if pic == nil then Lite.want[key] = true end  -- появится в следующем кадре
    if not pic then return end
    local f = min(w, h) * 0.82 / max(pic.w, pic.h)
    local dw, dh = pic.w * f / 2, pic.h * f / 2
    draw:AddImage(texId(pic.tex), V(x + w / 2 - dw, y + h / 2 - dh), V(x + w / 2 + dw, y + h / 2 + dh))
end

local B64 = {}
for i = 0, 63 do B64[('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'):byte(i + 1)] = i end
function Lite.decode(s)
    local out = {}
    for i = 1, #s, 4 do
        local a, b, c, d = s:byte(i, i + 3)
        local n = B64[a] * 262144 + B64[b] * 4096 + (B64[c] or 0) * 64 + (B64[d] or 0)
        out[#out + 1] = string.char(floor(n / 65536), floor(n / 256) % 256, n % 256):sub(1, B64[d] and 3 or B64[c] and 2 or 1)
    end
    return table.concat(out)
end

function Lite.card(draw, m, x, y, w, h)
    local it = m.items[1]
    local name = ui.gun and m.guns[ui.gun] and ui.gun or it and it.name
    Lite.paint(draw, m.cat, name, x, y, w, h)
end

function Lite.view(m, w, h)
    local k, draw, at, it = ui.k, imgui.GetWindowDrawList(), imgui.GetCursorScreenPos(), m.items[ui.item or 1]
    imgui.Dummy(V(w, h))
    draw:AddRectFilled(at, V(at.x + w, at.y + h), rgb(VIEWBG), 9 * k)
    Lite.paint(draw, it.kind, it.name, at.x, at.y, w, h - 30 * k)
    imgui.PushFont(ui.small)
    local s = fitText(L'Режим для слабых ПК: модели не показываются', w - 24 * k)
    draw:AddText(V(at.x + (w - imgui.CalcTextSize(s).x) / 2, at.y + h - 28 * k), rgb(0xC4C7D0), s)
    imgui.PopFont()
end

-- Режим сменили: отдать всю видеопамять, холст для моделей тоже. Только при закрытом меню, иначе картинки на экране дёрнутся.
-- Нарисованные иконки (Lite.png) весят мало и от режима не зависят, они остаются
function Lite.flip()
    Lite.on, Lite.want = cfg.lite, {}
    for name in pairs(Lite.pics) do if not Lite.png[name] then Lite.pics[name] = nil end end
    Pic.lost()
    for _, m in ipairs(Mods.list) do m.thumb, m.icon = nil, nil end
    ui.model, ui.sheet, ui.target, ui.spun, ui.err, ui.job = nil, nil, nil, nil, nil, nil
    GPU.releaseAll()
end

function Lite.load()  -- одна иконка за кадр
    local name = next(Lite.want)
    if not name then return end
    Lite.want[name] = nil
    Lite.pics[name] = false
    if Lite.png[name] then
        local data = Lite.decode(Lite.png[name])
        local ok, tex = pcall(imgui.CreateTextureFromFileInMemory, data, #data)
        if ok and tex then Lite.pics[name] = { tex = tex, w = 1, h = 1 } else log('icon ' .. name .. ': ' .. tostring(tex)) end
        return
    end
    local src = DB.find((DB.txd[name] or name) .. '.txd')
    local ok, list = pcall(function() return src and readTxd(src) or {} end)
    local best
    for _, t in ipairs(ok and list or {}) do
        if t.key == name .. 'icon' then best = t; break end
        if t.key:find('icon$') then best = best or t end
    end
    if best then
        local okT, tex = pcall(GPU.texture, best, 256)
        if okT then Lite.pics[name] = { tex = tex, w = best.w, h = best.h } end
    end
end

-- Загрузка и отрисовка до кадра imgui: за кадр либо одна загрузка, либо одна отрисовка -----
local function thumbStep(j)  -- картинка карточки: загрузить -> нарисовать -> убрать модель; true — готово
    local m = j.mod
    if j.drop then dropModel(j.drop); j.drop = nil; return m.thumb ~= nil end
    if j.v then
        local v, kind = j.v, m.items[j.i].kind
        local s = min(1, 680 / (ui.tw * 2))
        local w, h = floor(ui.tw * 2 * s), floor(ui.th * 2 * s)
        local q, keep = VIEW[kind] or VIEW.obj, {}
        for _, o in ipairs(ui.shown or {}) do if o.thumb then keep[o.thumb] = true end end
        j.v, j.drop = nil, v
        local cell = GPU.cell(w, h, now(), keep)
        local ok, e = pcall(function()
            if not cell then error(L'нет места для картинки', 0) end
            if not GPU.draw(v.mesh, cell, q.yaw, q.pitch, 1, true) then error(L'устройство занято', 0) end
        end)
        if ok then m.thumb = cell
        else
            if cell then GPU.cells[cell.cell] = nil end
            log(m.name .. ': ' .. u8:decode(tostring(e)))
        end
        return false
    end
    j.i = (j.i or 0) + 1
    local it = m.items[j.i]
    if j.i == 1 and (Pic.gallery(m) or not it and m.pics[1]) then  -- мод из одних картинок
        local ok, tex, S = pcall(Pic.texture, m.role.fist or m.role.site or m.pics[1], m)
        m.thumb = ok and { tex = tex, w = S, h = S } or { bad = true }
        return true
    end
    if not it or j.i > 3 then m.thumb = { bad = true }; return true end
    if it.model then
        local v, err = buildModel(m, it, 512)
        if v then j.v = v else log(m.name .. ': ' .. u8:decode(tostring(err))) end
        return false
    end
    local ok, list = pcall(readTxd, srcOf(it.txd))
    if ok and #list > 0 then
        local best = list[1]
        for _, t in ipairs(list) do if t.w * t.h > best.w * best.h and t.w * t.h <= 1048576 then best = t end end
        local ok2, tex = pcall(GPU.texture, best, 512)
        if ok2 and best.blank then release(tex)  -- полностью прозрачная: показывать нечего
        elseif ok2 then m.thumb = { tex = tex, w = best.w, h = best.h }; return true end
    end
    return false
end
local function makeIcon(m)  -- иконка оружия из txd мода: та, что игра рисует в углу экрана
    for _, it in ipairs(m.items) do
        if it.kind == 'weap' and it.txd then
            local ok, list = pcall(readTxd, srcOf(it.txd))
            local best
            for _, t in ipairs(ok and list or {}) do
                if t.key == it.name:lower() .. 'icon' then best = t; break end
                if t.key:find('icon$') then best = best or t end
            end
            if best then
                local ok2, tex = pcall(GPU.texture, best, 256)
                if ok2 then m.icon = { tex = tex, w = best.w, h = best.h }; return end
            end
        end
    end
end

function Mods.trim()  -- картинки карточек: держим последние, а не все сотни сразу
    local seen, old = {}, {}
    for _, m in ipairs(ui.shown or {}) do seen[m] = true end
    for _, m in ipairs(Mods.list) do
        if not seen[m] and (m.thumb and m.thumb.tex or m.icon and (not m.thumb or m.thumb.gone)) then old[#old + 1] = m end
    end
    if #old <= 60 then return end
    table.sort(old, function(a, b) return (a.made or 0) > (b.made or 0) end)
    for i = 41, #old do dropThumb(old[i]); old[i].thumb, old[i].icon = nil, nil end
end

local function before()
    if not ui.tw then return end
    if not cfg.lite then Lite.on = false end
    if cfg.lite then
        if not GPU.init() then return end
        Lite.load()
    elseif not GPU.prepare(VIEWBG) then
        if GPU.failed and ui.tab == 'model' then ui.err = GPU.failed end
        return
    elseif next(Lite.want) then Lite.load(); return end  -- иконка вместо картинки, которой нет
    local m, it = ui.mod, ui.mod and ui.mod.items[ui.item or 1]
    if it and ui.tab == 'model' and it.model and not cfg.lite and not ui.model and not ui.err then
        ui.model, ui.err = buildModel(m, it, 2048)
        ui.spun = nil
        return
    end
    if it and ui.tab == 'tex' and not ui.sheet and not ui.err then
        local src = it.txd and srcOf(it.txd) or locate(m, it.txdName, 'txd')
        local ok, list = pcall(function() return src and readTxd(src) or {} end)
        if ok then ui.sheet = list else ui.err = tostring(list) end
        return
    end
    if ui.sheet and ui.tab == 'tex' then  -- только те картинки, до которых долистали
        for _, t in ipairs(ui.sheet) do
            if t.want and not t.gpu and not t.bad then
                local ok, tex = pcall(GPU.texture, t, 1024)
                if ok then t.gpu = tex else t.bad = true end
                return
            end
        end
    end
    if cfg.lite then return end
    local stamp
    if ui.model and ui.tab == 'model' and ui.vw then
        local w, h = min(2048, floor(ui.vw * 2)), min(2048, floor(ui.vh * 2))
        if not ui.target or ui.target.w ~= w or ui.target.h ~= h then ui.target, ui.spun = { x = 0, y = 0, w = w, h = h }, nil end
        stamp = ui.yaw .. '|' .. ui.pitch .. '|' .. ui.zoom
    end
    if not stamp or ui.spun then  -- сначала большой вид, потом картинки списка
        if not ui.job then
            for _, q in ipairs(ui.shown or {}) do
                if not q.thumb or q.thumb.gone then q.thumb = nil; ui.job = { mod = q }; break end
            end
        end
        if ui.job then
            local j = ui.job
            local ok, done = pcall(thumbStep, j)
            if not ok then log(u8:decode(tostring(done))); j.mod.thumb = { bad = true } end
            if not ok or done then
                ui.job = nil
                dropModel(j.v); dropModel(j.drop)
                if not j.mod.icon then makeIcon(j.mod) end
                j.mod.made = now()
                Mods.trim()
            end
            return
        end
    end
    if stamp and ui.spun ~= stamp then
        local ok, err = pcall(GPU.draw, ui.model.mesh, ui.target, ui.yaw, ui.pitch, ui.zoom)
        if ok and err then ui.spun = stamp elseif not ok then log(u8:decode(tostring(err))); clearView(); ui.err = tostring(err) end
    end
end

-- Левая часть: карточки -----------------------------------------------------
local function toggleAt(draw, x, y, on)
    local k = ui.k
    local w, h = 38 * k, 20 * k
    draw:AddRectFilled(V(x, y), V(x + w, y + h), rgb(on and GREEN or 0x4A4D58), h / 2)
    draw:AddCircleFilled(V(on and x + w - h / 2 or x + h / 2, y + h / 2), h / 2 - 3 * k, rgb(0xFFFFFF), 20)
end

local function image(draw, tex, x, y, w, h, iw, ih)  -- вписать с сохранением пропорций
    local s = min(w / iw, h / ih)
    local dw, dh = iw * s, ih * s
    draw:AddImage(texId(tex), V(x + (w - dw) / 2, y + (h - dh) / 2), V(x + (w + dw) / 2, y + (h + dh) / 2))
end

local function card(m, w, h)
    local k, draw, at = ui.k, imgui.GetWindowDrawList(), imgui.GetCursorScreenPos()
    local x, y = at.x, at.y
    local th = floor(w * 0.56)
    ui.tw, ui.th = w, th
    local hit = imgui.InvisibleButton('##card' .. m.name, V(w, h))
    if not imgui.IsItemVisible() then return end
    ui.shown[#ui.shown + 1] = m
    if cfg.dev and not ui.drag and imgui.IsItemActive() and imgui.IsMouseDragging(0, 6 * k) then ui.drag = { mod = m, name = m.title } end
    local hot, sel_ = imgui.IsItemHovered(), ui.mod == m
    local mouse = imgui.GetIO().MousePos
    local sx, sy = x + w - 48 * k, y + th + 17 * k
    local onSwitch = mouse.x > sx - 8 * k and mouse.y > sy - 10 * k
    draw:AddRectFilled(at, V(x + w, y + h), rgb(hot and CARDHOT or CARD), 9 * k)
    draw:AddRectFilled(at, V(x + w, y + th), rgb(VIEWBG), 9 * k, 3)
    if m.thumb and m.thumb.gone then m.thumb = nil end
    if cfg.lite then Lite.card(draw, m, x, y, w, th)
    elseif m.thumb and not m.thumb.bad then
        if m.thumb.full then
            local a, b = GPU.uv(m.thumb)
            m.thumb.used = now()
            draw:AddImageRounded(texId(GPU.canvas.tex), at, V(x + w, y + th), a, b, rgb(0xFFFFFF), 9 * k, 3)
        else image(draw, m.thumb.tex, x + 8 * k, y + 8 * k, w - 16 * k, th - 16 * k, m.thumb.w, m.thumb.h) end
    elseif m.thumb then Lite.card(draw, m, x, y, w, th)
    else
        local s = L'Загрузка...'
        local q = imgui.CalcTextSize(s)
        draw:AddText(V(x + (w - q.x) / 2, y + (th - q.y) / 2), rgb(0x9599A3), s)
    end
    if m.icon then
        local s = floor(w * 0.24)
        image(draw, m.icon.tex, x + w - s - 6 * k, y + th - s - 5 * k, s, s, m.icon.w, m.icon.h)
    end
    local onHeart = false
    if m.cat == 'weap' then  -- сердечко: в любимые и обратно
        local hs, on = 26 * k, cfg.fav[m.name]
        local hx, hy = x + w - hs - 6 * k, y + 6 * k
        onHeart = hot and mouse.x >= hx and mouse.y <= hy + hs
        draw:AddCircleFilled(V(hx + hs / 2, hy + hs / 2), hs / 2, rgb(0x15161A, (on or hot) and 0.75 or 0.35), 24)
        icon(on and 'heartOn' or 'heart', V(hx, hy), hs, hs, hs * 1.15, on and ACCENT or onHeart and 0xFFFFFF or 0xC9CCD6)
        if onHeart then imgui.SetTooltip(on and L'Убрать из любимых' or L'Добавить в любимые') end
    end
    if sel_ then draw:AddRect(at, V(x + w, y + h), rgb(ACCENT), 9 * k, 15, 2 * k) end
    draw:AddText(V(x + 11 * k, y + th + 6 * k), rgb(m.on and 0xFFFFFF or 0xB4B7C0), fitText(m.title, w - 70 * k))
    imgui.PushFont(ui.small)
    local note, tone = m.sub, 0x9599A3
    if m.restart then note, tone = L'нужен перезапуск', WARN
    elseif m.on and m.count > 0 and m.lost >= m.count then note, tone = L'перекрыт другим модом', WARN end
    draw:AddText(V(x + 11 * k, y + th + 28 * k), rgb(tone), fitText(note, w - 70 * k))
    imgui.PopFont()
    toggleAt(draw, sx, sy, m.on)
    if hit and not ui.drag then
        if onHeart then cfg.fav[m.name] = not cfg.fav[m.name] or nil; saveCfg()
        elseif not onSwitch then pickMod(m)
        else
            local sel, _, dirty = nil, nil, false
            if sel_ then sel, _, dirty = selection(m) end
            if dirty and not m.on then Mods.choose(m, sel) else Mods.toggle(m, not m.on) end
        end
    end
end

local function matches(text, query) return query == '' or text:lower():find(query:lower(), 1, true) ~= nil end

local function gunFilter(w, h)  -- кнопка с тремя полосками: какое оружие показывать
    local k, count, list, loved = ui.k, {}, {}, 0
    for _, m in ipairs(Mods.list) do
        if m.tab == 'weap' and cfg.fav[m.name] then loved = loved + 1 end
        if m.tab == 'weap' then for g in pairs(m.guns) do
            if not count[g] then count[g] = 0; list[#list + 1] = g end
            count[g] = count[g] + 1
        end end
    end
    table.sort(list, function(a, b) return (WEAPON[a] or a) < (WEAPON[b] or b) end)
    local at = imgui.GetCursorScreenPos()
    if button('##guns_open', w, h, ui.gun and ACCENT or nil) then imgui.OpenPopup('##guns') end
    local hot = imgui.IsItemHovered()
    icon('menu', at, h, h, h * 1.1, (hot or ui.gun) and 0xFFFFFF or 0xC9CCD6)
    if ui.gun then
        local s = fitText(WEAPON[ui.gun] or show(ui.gun), w - h - 10 * k)
        imgui.GetWindowDrawList():AddText(V(at.x + h, at.y + (h - imgui.CalcTextSize(s).y) / 2), rgb(0xFFFFFF), s)
    end
    if hot then imgui.SetTooltip(L'Какое оружие показывать') end
    imgui.SetNextWindowPos(V(at.x + w, at.y + h + 6 * k), imgui.Cond.Always, V(1, 0))
    if imgui.BeginPopup('##guns') then
        local function line(name, n, value)
            local p, rw = imgui.GetCursorScreenPos(), 230 * k
            if imgui.Selectable(name .. '##gun', ui.gun == value, 0, V(rw, 24 * k)) then ui.gun = value end
            local s = tostring(n)
            imgui.GetWindowDrawList():AddText(V(p.x + rw - imgui.CalcTextSize(s).x - 4 * k, p.y), rgb(0x9599A3), s)
        end
        line(L'Всё оружие', Mods.cats.weap or 0, nil)
        for _, g in ipairs(list) do line(WEAPON[g] or show(g), count[g], g) end
        line(WEAPON['*fav'], loved, '*fav')
        imgui.EndPopup()
    end
end

local function pager(w, pages, st, small)  -- << <  1 2 3 4 5 ... 20  > >>;  st хранит номер страницы: сам ui или ui.book
    local k = ui.k
    local s, gap = (small and 34 or 40) * k, (small and 5 or 7) * k
    local keys, total
    local function span(a, b) for i = a, b do keys[#keys + 1] = i end end
    local function width(q) return q == '...' and st.pageEdit and (small and 60 or 72) * k or max(s, imgui.CalcTextSize(tostring(q)).x + (small and 12 or 18) * k) end
    for run = 5, 1, -1 do  -- не помещается: показываем меньше номеров
        keys = {}
        if pages <= run + 2 then span(1, pages)
        elseif st.page <= pages - run + 1 then
            local a = max(1, st.page - floor(run / 2))
            span(a, a + run - 1); keys[#keys + 1] = '...'; span(pages, pages)
        else span(1, 1); keys[#keys + 1] = '...'; span(pages - run + 1, pages) end
        total = 4 * s + 3 * gap + #keys * gap
        for _, q in ipairs(keys) do total = total + width(q) end
        if total <= w then break end
    end
    local to
    imgui.SetCursorPosX(max(0, (w - total) / 2))
    local start, finish = st.page <= 1, st.page >= pages
    if iconButton('first', L'Первая страница', nil, s, start) then to = 1 end
    imgui.SameLine(nil, gap)
    if iconButton('prev', L'Назад', nil, s, start) then to = st.page - 1 end
    for _, q in ipairs(keys) do
        imgui.SameLine(nil, gap)
        if q ~= '...' then
            if button(q .. '##page', width(q), s, q == st.page and ACCENT or nil) then to = q end
        elseif st.pageEdit then
            local f = imgui.InputTextFlags
            if st.pageEdit == 1 then imgui.SetKeyboardFocusHere() end
            imgui.PushItemWidth(width(q))
            imgui.PushStyleVarVec2(imgui.StyleVar.FramePadding, V(10 * k, (s - imgui.GetFontSize()) / 2))
            local enter = imgui.InputText('##pageno', ui.pageText, 8, f.CharsDecimal + f.EnterReturnsTrue)
            imgui.PopStyleVar()
            imgui.PopItemWidth()
            st.pageEdit = st.pageEdit + 1
            if enter then to = tonumber(ffi.string(ui.pageText)) or st.page end
            if enter or (st.pageEdit > 4 and not imgui.IsItemActive()) then st.pageEdit = nil end
        else
            if button('...##pagedots', width(q), s) then
                ui.pageEdit = nil
                if ui.book then ui.book.pageEdit = nil end
                st.pageEdit = 1
                imgui.StrCopy(ui.pageText, '')
            end
            if imgui.IsItemHovered() then imgui.SetTooltip(L'Ввести номер страницы') end
        end
    end
    imgui.SameLine(nil, gap)
    if iconButton('next', L'Вперёд', nil, s, finish) then to = st.page + 1 end
    imgui.SameLine(nil, gap)
    if iconButton('last', L'Последняя страница: ' .. pages, nil, s, finish) then to = pages end
    if to then st.page = max(1, min(pages, floor(to))) end
end

function L.apply()  -- названия, которые лежат в таблицах, а не берутся при рисовании
    if not L.weapon then
        L.weapon = {}
        for id, name in pairs(WEAPON) do L.weapon[id] = name end
        for _, r in ipairs(Pic.roles) do r.ru = r.title end
    end
    for id, name in pairs(L.weapon) do WEAPON[id] = L(name) end
    for _, r in ipairs(Pic.roles) do r.title = L(r.ru) end
    for _, c in ipairs(CATS) do c[2] = L(c.ru); CATNAME[c[1]] = c[2] end
    Tabs.names()
end

function L.flag()  -- переключатель языка: на кнопке флаг того, который сейчас выбран
    local s, at = 40 * ui.k, imgui.GetCursorScreenPos()
    local hit = button('##lang', s, s)
    if imgui.IsItemHovered() then imgui.SetTooltip(L'Язык: русский. Нажми, чтобы включить английский') end
    Lite.paint(imgui.GetWindowDrawList(), 'flag_' .. cfg.lang, nil, at.x, at.y, s, s)
    Lite.want.flag_ru, Lite.want.flag_en = Lite.pics.flag_ru == nil or nil, Lite.pics.flag_en == nil or nil  -- оба заранее, чтобы при нажатии кнопка не мигнула пустой
    if hit then
        cfg.lang = cfg.lang == 'en' and 'ru' or 'en'
        saveCfg()
        L.apply()
        Apply.text, ui.bind = nil, nil
        ui.rescan = true  -- подписи под карточками собраны при просмотре папки
    end
end

function Tabs.sorter(s)  -- кнопка порядка карточек
    local k, at = ui.k, imgui.GetCursorScreenPos()
    local mine = cfg.sort ~= 'name'
    if button('##sort_open', s, s, mine and ACCENT or nil) then imgui.OpenPopup('##sort') end
    local hot = imgui.IsItemHovered()
    icon('sort', at, s, s, s * 1.1, (hot or mine) and 0xFFFFFF or 0xC9CCD6)
    if hot then imgui.SetTooltip(L'Порядок модов') end
    imgui.SetNextWindowPos(V(at.x + s, at.y + s + 6 * k), imgui.Cond.Always, V(1, 0))
    if imgui.BeginPopup('##sort') then
        for _, q in ipairs({ { 'name', L'По имени' }, { 'on', L'Сначала включённые' }, { 'new', L'Сначала новые' }, { 'size', L'Сначала тяжёлые' } }) do
            if imgui.Selectable(q[2] .. '##sort' .. q[1], cfg.sort == q[1], 0, V(200 * k, 24 * k)) then cfg.sort = q[1]; saveCfg(); Mods.arrange() end
        end
        imgui.EndPopup()
    end
end

function Tabs.editor(want)  -- окошко «Новая вкладка» или правка готовой; want: какую открыть
    local k = ui.k
    if want then
        local _, c = Tabs.find(want)
        ui.tabEdit = want
        imgui.StrCopy(ui.tabText, c and c[2] or '')
        imgui.OpenPopup('##tabedit')
    end
    if not imgui.BeginPopup('##tabedit') then ui.tabEdit = nil; return end
    local id = ui.tabEdit
    if not id then imgui.CloseCurrentPopup(); imgui.EndPopup(); return end
    local fresh, wide = id == 'new', 260 * k
    imgui.TextUnformatted(fresh and L'Новая вкладка' or L'Название вкладки')
    if imgui.IsWindowAppearing() then imgui.SetKeyboardFocusHere() end
    imgui.PushItemWidth(wide)
    local enter = imgui.InputText('##tabname', ui.tabText, 40, imgui.InputTextFlags.EnterReturnsTrue + imgui.InputTextFlags.AutoSelectAll)
    imgui.PopItemWidth()
    local done
    if button((fresh and L'Добавить' or L'Сохранить') .. '##tabok', wide, 34 * k, ACCENT) or enter then
        local name = Tabs.clean(ffi.string(ui.tabText))
        if name == '' then Apply.say(L'Напиши название вкладки', true)
        elseif Tabs.taken(name, id) then Apply.say(L'Такая вкладка уже есть: ' .. name, true)
        elseif fresh then ui.cat = Tabs.add(name); done = true
        else
            local _, c = Tabs.find(id)
            if c then c[2] = name; Tabs.changed() end
            done = true
        end
    end
    if fresh then  -- удалённые стандартные вкладки
        for _, c in ipairs(CATS) do
            if Tabs.gone[c[1]] and button(L'Вернуть «' .. c[2] .. L'»##back' .. c[1], wide, 34 * k) then
                Tabs.gone[c[1]] = nil
                Tabs.fill(); Tabs.changed()
                ui.cat, done = c[1], true
            end
        end
    elseif id ~= 'other' and button(L'Удалить вкладку##tabdel', wide, 34 * k) then
        local _, c = Tabs.find(id)
        ui.ask = { title = L'Удалить вкладку?', text = L'Вкладки «' .. c[2] .. L'» больше не будет. Сами моды останутся: они перейдут в свои обычные вкладки или в «Прочее».', run = function() Tabs.remove(id) end }
        done = true
    end
    if done then ui.tabEdit = nil; imgui.CloseCurrentPopup() end
    imgui.EndPopup()
end

function Tabs.confirm(sw, sh)  -- общий вопрос «Да / Нет»: ui.ask = { title, text, run, check }
    local k, q, f = ui.k, ui.ask, imgui.WindowFlags
    if q and not ui.askOpen then imgui.OpenPopup('##ask'); ui.askOpen = true end
    imgui.SetNextWindowPos(V(sw / 2, sh / 2), imgui.Cond.Always, V(0.5, 0.5))
    imgui.SetNextWindowSize(V(440 * k, 0), imgui.Cond.Always)
    if imgui.BeginPopupModal('##ask', nil, f.NoTitleBar + f.NoResize + f.NoMove + f.AlwaysAutoResize) then
        if not q then imgui.CloseCurrentPopup()
        else
            imgui.PushFont(ui.big); imgui.TextUnformatted(q.title); imgui.PopFont()
            wrapped(q.text, 0xECECF0)
            if q.check then
                q.flag = q.flag or imgui.new.bool(false)
                imgui.Checkbox(q.check .. '##askcheck', q.flag)
            end
            imgui.Dummy(V(0, 4 * k))
            local half = (imgui.GetContentRegionAvail().x - 10 * k) / 2
            local yes_ = button(L'Да##askyes', half, 42 * k, 0xC9372C)
            imgui.SameLine()
            local no_ = button(L'Нет##askno', half, 42 * k)
            if yes_ or no_ then ui.ask = nil; imgui.CloseCurrentPopup() end
            if yes_ then q.run(q.flag and q.flag[0]) end
        end
        imgui.EndPopup()
    end
    if not ui.ask then ui.askOpen = nil end
end

function Tabs.resetAll(tabs)  -- настройки как после установки; моды и любимое оружие не трогаем
    cfg.key, cfg.spin, cfg.volume, cfg.mine, cfg.lite, cfg.sort, cfg.dev = 0x78, true, 60, false, false, 'name', false
    saveCfg()
    if tabs then os.remove(Tabs.file); Tabs.load(); Tabs.count() end
    Mods.arrange()
    ui.held, ui.bind = nil, nil
    Apply.say(L'Настройки сброшены')
end

local function leftPart(w, h)
    local k = ui.k
    imgui.BeginChild('##left', V(w, h), false, imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoScrollWithMouse)
    local tabs, need, known = {}, cfg.dev and 38 * k or 0, false
    for _, c in ipairs(Tabs.list) do
        local n = Mods.cats[c[1]] or 0
        if n > 0 or cfg.dev or not CATNAME[c[1]] then  -- пустые стандартные вкладки видны только в режиме разработчика
            local label = c[2] .. '  ' .. n
            tabs[#tabs + 1] = { c[1], label, imgui.CalcTextSize(label).x, c[2] }
            need = need + tabs[#tabs][3]
            known = known or c[1] == ui.cat
        end
    end
    if not known then ui.cat = 'all' end
    local pad = max(8 * k, min(24 * k, floor((w - need - (#tabs - 1) * 6 * k) / max(1, #tabs)) - 1))  -- все разделы в одну строку
    local drag, mouse, want, target = ui.drag, imgui.GetIO().MousePos, nil, nil
    for i, c in ipairs(tabs) do
        if i > 1 then
            imgui.SameLine(nil, 6 * k)
            if imgui.GetContentRegionAvail().x < c[3] + pad then imgui.NewLine() end
        end
        imgui.PushStyleVarVec2(imgui.StyleVar.FramePadding, V(0, 6 * k))
        local at, fixed = imgui.GetCursorScreenPos(), c[1] == 'all'
        local over = drag and not fixed and c[1] ~= (drag.tab or drag.mod.tab) and mouse.x >= at.x and mouse.x < at.x + c[3] + pad and mouse.y >= at.y and mouse.y < at.y + 32 * k
        if over then target = c end
        if button(c[2] .. '##cat' .. c[1], c[3] + pad, 32 * k, over and GREEN or ui.cat == c[1] and ACCENT or nil) and not drag then ui.cat = c[1] end
        imgui.PopStyleVar()
        if cfg.dev and not fixed and not drag then
            if imgui.IsItemActive() and imgui.IsMouseDragging(0, 6 * k) then ui.drag = { tab = c[1], name = c[4] }
            elseif imgui.IsItemClicked(1) then want = c[1]
            elseif imgui.IsItemHovered() then imgui.SetTooltip(L'Правая кнопка мыши: переименовать' .. (c[1] ~= 'other' and L' или удалить' or '') .. L'\nПотяни, чтобы переставить') end
        end
    end
    if cfg.dev then
        imgui.SameLine(nil, 6 * k)
        if imgui.GetContentRegionAvail().x < 32 * k then imgui.NewLine() end
        if iconButton('plus', not drag and L'Добавить вкладку' or nil, nil, 32 * k) then want = 'new' end
    end
    Tabs.editor(want)
    if drag then
        if imgui.IsMouseDown(0) then
            imgui.BeginTooltip()
            imgui.TextUnformatted(drag.name)
            if drag.mod then
                imgui.PushStyleColor(imgui.Col.Text, target and C4(0.24, 0.80, 0.50, 1) or C4(0.58, 0.60, 0.64, 1))
                imgui.TextUnformatted(target and L'Переложить в «' .. target[4] .. L'»' or L'Перетащи на нужную вкладку')
                imgui.PopStyleColor()
            end
            imgui.EndTooltip()
        elseif target and drag.mod then
            Tabs.move(drag.mod, target[1])
            Apply.say(L'Теперь во вкладке «' .. target[4] .. L'»: ' .. drag.name)
        elseif target then Tabs.place(drag.tab, target[1]) end
    end
    local gun, fh = ui.cat == 'weap', imgui.GetFrameHeight()
    if ui.gun and ui.gun ~= '*fav' then  -- последний мод на это оружие могли удалить
        local some = false
        for _, m in ipairs(Mods.list) do some = some or m.guns[ui.gun] end
        if not some then ui.gun = nil end
    end
    local gw = ui.gun and fh + 12 * k + min(160 * k, imgui.CalcTextSize(WEAPON[ui.gun] or show(ui.gun)).x) or fh
    imgui.PushItemWidth(w - fh - 8 * k - (gun and gw + 8 * k or 0))
    imgui.InputTextWithHint('##search', L'Поиск по названию мода или модели', ui.search, 64)
    imgui.PopItemWidth()
    imgui.SameLine(nil, 8 * k); Tabs.sorter(fh)
    if gun then imgui.SameLine(nil, 8 * k); gunFilter(gw, fh) end

    local q, gap, list = ffi.string(ui.search), 10 * k, {}
    for _, m in ipairs(Mods.list) do
        local fits = ui.cat == 'all' or m.tab == ui.cat and (not gun or gunFits(m))
        if fits and not matches(m.title, q) then
            fits = false
            for _, it in ipairs(m.items) do
                if matches(it.name, q) or matches(itemTitle(it), q) or tostring(it.id) == q then fits = true; break end
            end
        end
        if fits then list[#list + 1] = m end
    end
    local cw = floor((w - gap * 2 - 2 * k) / 3)
    local ch, foot = floor(cw * 0.56) + 54 * k, 48 * k
    local room = imgui.GetContentRegionAvail().y
    local size = 3 * max(1, floor((room - foot + gap) / (ch + gap)))
    local pages = max(1, math.ceil(#list / size))
    local key = ui.cat .. '|' .. q .. '|' .. (gun and ui.gun or '') .. '|' .. cfg.sort
    if key ~= ui.pageKey then ui.page, ui.pageKey, ui.pageEdit = 1, key, nil end
    if ui.reach then
        for i, m in ipairs(list) do if m == ui.reach then ui.page = math.ceil(i / size) end end
        ui.reach = nil
    end
    ui.page = max(1, min(pages, ui.page))

    imgui.BeginChild('##cards', V(0, room - foot), false, imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoScrollWithMouse)
    local wheel = imgui.GetIO().MouseWheel
    if wheel ~= 0 and imgui.IsWindowHovered() and now() - (ui.wheeled or 0) > 0.12 then  -- колесо тоже листает
        ui.wheeled = now()
        ui.page = max(1, min(pages, ui.page + (wheel < 0 and 1 or -1)))
    end
    ui.shown = {}
    local at = imgui.GetCursorPos()
    for n = 0, size - 1 do
        local m = list[(ui.page - 1) * size + n + 1]
        if not m then break end
        imgui.SetCursorPos(V(at.x + n % 3 * (cw + gap), at.y + floor(n / 3) * (ch + gap)))
        card(m, cw, ch)
    end
    if #list == 0 then imgui.TextDisabled(#Mods.list == 0 and L'В папке modloader нет модов' or gun and ui.gun == '*fav' and q == '' and L'Любимых пока нет. Нажми на сердечко в углу карточки, и оружие появится здесь.'
        or q == '' and not (gun and ui.gun) and (cfg.dev and L'Здесь пусто. Перетащи сюда карточку мода из другой вкладки.' or L'Здесь пусто. Включи в настройках режим разработчика и перетащи сюда моды.') or L'Ничего не нашлось') end
    imgui.EndChild()
    if drag and not imgui.IsMouseDown(0) then ui.drag = nil end  -- только после карточек: отпускание мыши не должно стать нажатием
    if pages > 1 then
        imgui.SetCursorPosY(h - 40 * k)
        pager(w, pages, ui)
    end
    imgui.EndChild()
end

-- Правая часть: просмотр ------------------------------------------------------
local function centered(draw, at, w, h, text, tone)
    local s = fitText(text, w - 30 * ui.k)
    local q = imgui.CalcTextSize(s)
    draw:AddText(V(at.x + (w - q.x) / 2, at.y + (h - q.y) / 2), rgb(tone or 0x9599A3), s)
end

local function modelView(w, h)
    local k, draw, at = ui.k, imgui.GetWindowDrawList(), imgui.GetCursorScreenPos()
    ui.vw, ui.vh = w, h
    imgui.InvisibleButton('##view', V(w, h))
    local io_ = imgui.GetIO()
    if imgui.IsItemActive() then
        ui.yaw = ui.yaw + io_.MouseDelta.x * 0.010 / k
        ui.pitch = max(-1.4, min(1.4, ui.pitch + io_.MouseDelta.y * 0.008 / k))
        ui.held = true
    elseif cfg.spin and not ui.held then ui.yaw = ui.yaw + io_.DeltaTime * 0.6 end
    if imgui.IsItemHovered() and io_.MouseWheel ~= 0 then ui.zoom = max(0.5, min(5, ui.zoom * (1 + io_.MouseWheel * 0.12))) end
    if imgui.IsItemHovered() and imgui.IsMouseDoubleClicked(0) then
        local v = VIEW[ui.mod.items[ui.item].kind] or VIEW.obj
        ui.yaw, ui.pitch, ui.zoom, ui.held = v.yaw, v.pitch, 1, nil
    end
    draw:AddRectFilled(at, V(at.x + w, at.y + h), rgb(VIEWBG), 9 * k)
    if ui.err then centered(draw, at, w, h, L'Не показать: ' .. ui.err, WARN); return end
    if not ui.model or not ui.target or not ui.spun then centered(draw, at, w, h, L'Загрузка...'); return end
    local ua, ub = GPU.uv(ui.target)
    draw:AddImageRounded(texId(GPU.canvas.tex), at, V(at.x + w, at.y + h), ua, ub, rgb(0xFFFFFF), 9 * k, 15)
    imgui.PushFont(ui.small)
    local from = {}
    if ui.model.modelFrom then from[#from + 1] = L'модель: ' .. ui.model.modelFrom end
    if ui.model.from then from[#from + 1] = L'текстура: ' .. ui.model.from end
    if #from > 0 then draw:AddText(V(at.x + 12 * k, at.y + 9 * k), rgb(0xC4C7D0), fitText(table.concat(from, ',  '), w - 24 * k)) end
    if imgui.IsItemHovered() and not imgui.IsItemActive() then
        local s = L'Мышь: повернуть    Колесо: ближе    Двойной клик: сброс'
        draw:AddText(V(at.x + (w - imgui.CalcTextSize(s).x) / 2, at.y + h - 24 * k), rgb(0xC4C7D0), s)
    end
    imgui.PopFont()
end

-- o: mark — подпись и выделение, pick — нажали, fav — в любимых ли, flip — нажали на сердечко, rows — страница на столько строк
local function grid(id, w, h, list, title, texOf, o)
    local k = ui.k
    o = o or {}
    local mark, pick = o.mark, o.pick
    imgui.BeginChild(id, V(w, h), false, o.rows and imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoScrollWithMouse or 0)
    local n, gap = (o.rows or #list > 4) and 3 or #list < 2 and 1 or 2, 8 * k
    local cw = floor((imgui.GetContentRegionAvail().x - gap * (n - 1)) / n)
    local ih = n == 1 and h - 26 * k or floor(cw * 0.75)
    if o.rows then ih = min(ih, floor((h - o.rows * 20 * k - (o.rows - 1) * 9 * k - 2) / o.rows)) end
    for i, t in ipairs(list) do
        if (i - 1) % n ~= 0 then imgui.SameLine(nil, gap) end
        local at, draw = imgui.GetCursorScreenPos(), imgui.GetWindowDrawList()
        imgui.Dummy(V(cw, ih + 20 * k))
        if t.reveal then t.reveal = nil; imgui.SetScrollHereY(0.5) end
        local over, hs = imgui.IsItemHovered(), 28 * k
        local hx, hy, mp = at.x + cw - hs - 4 * k, at.y + 4 * k, imgui.GetIO().MousePos
        local onHeart = over and o.flip and mp.x >= hx and mp.y <= hy + hs
        if onHeart then
            imgui.SetTooltip(o.fav(t) and L'Убрать из любимых' or L'Добавить в любимые')
            if imgui.IsMouseClicked(0) then o.flip(t) end
        elseif pick and over and imgui.IsMouseClicked(0) then pick(t) end
        if imgui.IsItemVisible() then
            draw:AddRectFilled(at, V(at.x + cw, at.y + ih), rgb(VIEWBG), 7 * k)
            local tex, tw, tht = texOf(t)
            if tex then image(draw, tex, at.x + 5 * k, at.y + 5 * k, cw - 10 * k, ih - 10 * k, tw, tht)
            else centered(draw, at, cw, ih, t.bad and (t.why or L'не читается') or '...') end
            imgui.PushFont(ui.small)
            draw:AddText(V(at.x + 3 * k, at.y + ih + 2 * k), rgb(0x9599A3), fitText(title(t), cw - 6 * k))
            local label, chosen
            if mark then label, chosen = mark(t) end
            if chosen then draw:AddRect(at, V(at.x + cw, at.y + ih), rgb(ACCENT), 7 * k, 15, 2 * k) end
            if label then
                local q = imgui.CalcTextSize(label)
                draw:AddRectFilled(V(at.x + 6 * k, at.y + 6 * k), V(at.x + q.x + 18 * k, at.y + q.y + 12 * k), rgb(GREEN), 5 * k)
                draw:AddText(V(at.x + 12 * k, at.y + 9 * k), rgb(0x15161A), label)
            end
            imgui.PopFont()
            if o.flip then
                local on = o.fav(t)
                draw:AddCircleFilled(V(hx + hs / 2, hy + hs / 2), hs / 2, rgb(0x15161A, (on or over) and 0.75 or 0.35), 24)
                icon(on and 'heartOn' or 'heart', V(hx, hy), hs, hs, hs * 1.15, on and ACCENT or onHeart and 0xFFFFFF or 0xC9CCD6)
            end
        end
    end
    if #list == 0 then wrapped(o.empty or L'Текстур нет', 0x9599A3) end
    imgui.EndChild()
end

function Pic.page(id, w, h, list, key, title, texOf, o)  -- то же, что grid, но большой список по девять на странице
    o = o or {}
    if #list <= 9 then grid(id, w, h, list, title, texOf, o); return end
    local k, at = ui.k, imgui.GetCursorScreenPos()
    if not ui.book or ui.book.key ~= key then ui.book = { key = key, page = 1 } end
    local st, pages = ui.book, math.ceil(#list / 9)
    for i, t in ipairs(list) do if t.reveal then st.page = math.ceil(i / 9); t.reveal = nil end end
    local mp, wheel = imgui.GetIO().MousePos, imgui.GetIO().MouseWheel
    if wheel ~= 0 and imgui.IsWindowHovered(imgui.HoveredFlags.ChildWindows) and mp.x >= at.x and mp.x < at.x + w and mp.y >= at.y and mp.y < at.y + h
        and now() - (ui.wheeled or 0) > 0.12 then
        ui.wheeled = now()
        st.page = st.page + (wheel < 0 and 1 or -1)
    end
    st.page = max(1, min(pages, st.page))
    local part, first = {}, (st.page - 1) * 9
    for i, t in ipairs(list) do if i > first and i <= first + 9 then part[#part + 1] = t else t.want = nil end end
    o.rows = 3
    grid(id, w, h - 42 * k, part, title, texOf, o)
    imgui.SetCursorScreenPos(V(at.x, at.y + h - 36 * k))
    pager(w, pages, st, true)
    imgui.SetCursorScreenPos(V(at.x, at.y + h + 9 * k))
end

function Pic.filter(m, right)  -- кнопка с тремя полосками: все картинки или любимые; right — правый край
    local k, n = ui.k, 0
    for _, f in ipairs(m.pics) do if m.fav[f.rel] then n = n + 1 end end
    local h, label = 30 * k, L'Любимые'
    imgui.SameLine()
    local w = ui.fav and h + 10 * k + imgui.CalcTextSize(label).x or h
    if imgui.GetCursorPosX() + w > right then w = h end
    imgui.SameLine(right - w)
    local at = imgui.GetCursorScreenPos()
    if button('##pics_open', w, h, ui.fav and ACCENT or nil) then imgui.OpenPopup('##picsmenu') end
    local hot = imgui.IsItemHovered()
    icon('menu', at, h, h, h * 1.1, (hot or ui.fav) and 0xFFFFFF or 0xC9CCD6)
    if w > h then imgui.GetWindowDrawList():AddText(V(at.x + h, at.y + (h - imgui.CalcTextSize(label).y) / 2), rgb(0xFFFFFF), label) end
    if hot then imgui.SetTooltip(L'Какие картинки показывать') end
    imgui.SetNextWindowPos(V(at.x + w, at.y + h + 6 * k), imgui.Cond.Always, V(1, 0))
    if imgui.BeginPopup('##picsmenu') then
        for _, q in ipairs({ { L'Все картинки', #m.pics, nil }, { label, n, true } }) do
            local p, rw = imgui.GetCursorScreenPos(), 200 * k
            if imgui.Selectable(q[1] .. '##picsel', ui.fav == q[3], 0, V(rw, 24 * k)) then
                ui.fav = q[3]
                if ui.pic and not q[3] then ui.pic.reveal = true end
            end
            local s = tostring(q[2])
            imgui.GetWindowDrawList():AddText(V(p.x + rw - imgui.CalcTextSize(s).x - 4 * k, p.y), rgb(0x9599A3), s)
        end
        imgui.EndPopup()
    end
end

local function picSize(tex)  -- размер картинки PNG/JPG берём у самой текстуры
    local d = ffi.new('uint32_t[8]')
    local ok = pcall(function() ffi.cast(ffi.typeof('long(__stdcall*)(void*, unsigned, void*)'), ffi.cast(PPP, tex)[0][17])(ffi.cast('void*', tex), 0, d) end)
    if ok and d[6] > 0 and d[7] > 0 then return d[6], d[7] end
    return 1, 1
end

local function soundView(m, w, h)
    local k = ui.k
    local at0 = imgui.GetCursorScreenPos()
    imgui.GetWindowDrawList():AddRectFilled(at0, V(at0.x + w, at0.y + h), rgb(0x1C1D22), 9 * k)
    imgui.BeginChild('##snd', V(w, h), false)
    local draw, rh = imgui.GetWindowDrawList(), 38 * k
    local rw, place = imgui.GetContentRegionAvail().x - 4 * k, Sound.place()
    for i, f in ipairs(m.sounds) do
        local at = imgui.GetCursorScreenPos()
        local hit = imgui.InvisibleButton('##snd' .. i, V(rw, rh))
        if imgui.IsItemVisible() then
            local hot, on, s = imgui.IsItemHovered(), Sound.now and Sound.now.path == f.path, Sound.info(f)
            draw:AddRectFilled(at, V(at.x + rw, at.y + rh), rgb((hot or on) and CARDHOT or CARD), 7 * k)
            if on and place then draw:AddRectFilled(V(at.x, at.y + rh - 3 * k), V(at.x + rw * place, at.y + rh), rgb(ACCENT), 1.5 * k) end
            icon(on and 'stop' or 'play', at, 40 * k, rh, 30 * k, on and ACCENT or hot and 0xFFFFFF or 0xC9CCD6)
            local time = s.bad and L'не читается' or string.format(s.len < 10 and L'%.2f с' or L'%.1f с', s.len)
            local tw = imgui.CalcTextSize(time)
            draw:AddText(V(at.x + 42 * k, at.y + (rh - tw.y) / 2), rgb(on and 0xFFFFFF or 0xD5D7DE), fitText(f.label, rw - tw.x - 70 * k))
            draw:AddText(V(at.x + rw - tw.x - 12 * k, at.y + (rh - tw.y) / 2), rgb(0x9599A3), time)
            if hit then if on then Sound.stop() else Sound.play(f) end end
        end
    end
    imgui.EndChild()
end

function Pic.pick(m, r, f)  -- сделать картинку фистом или прицелом; повторно — убрать
    if m.role[r.id] == f then m.picks[r.id] = '-' else m.picks[r.id] = f.rel end

    Pic.apply(m, r.title .. (m.picks[r.id] == '-' and L' убран' or ': ' .. show(f.name)), m.picks[r.id] ~= '-')
end

function Pic.apply(m, note, on)
    if not Pic.save(m) then return end
    local tab, sel = ui.tab, ui.sel
    inspect(m)
    Mods.refresh()
    if #m.items == 0 or Pic.gallery(m) then dropThumb(m); m.thumb, m.icon = nil, nil end
    ui.tab, ui.sel = tab, sel
    local only = true  -- кроме картинок, ничего нет: можно сразу включить
    for key in pairs(m.set) do only = only and key:sub(1, 1) == '*' end
    if on and not m.on and only then Mods.toggle(m, true, note); return end
    local ok, bad = pcall(Pic.sync)
    if not ok then log('pic: ' .. tostring(bad)); bad = L'Не получилось сменить картинку' end
    Apply.say(bad or note .. (on and not m.on and L'. Включи мод, чтобы увидеть' or ''), bad ~= nil)
end

function Pic.bar(m, w)  -- кнопки под картинками
    local k, t = ui.k, ui.pic
    local f = t and t.f
    if not f then
        imgui.AlignTextToFramePadding()
        imgui.TextDisabled(L'Нажми на картинку, чтобы сделать её фистом или прицелом')
        return
    end
    -- одна кнопка: чем картинка похожа быть. Вторая нужна, только чтобы убрать то, что выбрали раньше
    local list = {}
    for _, r in ipairs(Pic.roles) do if t.kind == r.id or m.role[r.id] == f then list[#list + 1] = r end end
    if #list == 0 then
        imgui.AlignTextToFramePadding()
        imgui.TextDisabled(t.bad and L'Картинка не читается' or L'Загрузка...')
    end
    local bw = floor((w - 6 * k * (#list - 1)) / max(1, #list))
    for i, r in ipairs(list) do
        if i > 1 then imgui.SameLine(nil, 6 * k) end
        local on = m.role[r.id] == f
        if button((r.id == 'fist' and (on and L'Убрать фист' or L'Сделать фистом') or (on and L'Убрать прицел' or L'Сделать прицелом')) .. '##role' .. r.id, bw, 34 * k, not on and GREEN or nil) then
            ui.role = { m = m, r = r, f = f }
        end
    end
end

function Pic.click()  -- в начале следующего кадра: картинки этого кадра уже отданы на отрисовку
    local q = ui.role
    ui.role = nil
    if not q or Mods.byName[q.m.name] ~= q.m then return end
    if Apply.wait or Mods.job or Mods.removing then Apply.say(L'Подожди, ModLoader ещё применяет прошлые изменения', true); return end
    Pic.pick(q.m, q.r, q.f)
end

local function viewArea(m, w, h)
    if ui.tab == 'snd' then soundView(m, w, h)
    elseif ui.tab == 'pics' then
        if not ui.pics then
            ui.pics = {}
            for i, f in ipairs(m.pics) do ui.pics[i] = { f = f } end
            for _, t in ipairs(ui.pics) do if t.f == m.role.fist or t.f == m.role.site then ui.pic = ui.pic or t end end
            if #ui.pics == 1 then ui.pic = ui.pics[1] end
            if ui.pic then ui.pic.reveal = true end  -- среди сотен картинок сразу показать выбранную
        end
        local fresh = false  -- за кадр читаем одну картинку, большие открываются не сразу
        local list = ui.pics
        if ui.fav then
            list = {}
            for _, t in ipairs(ui.pics) do if m.fav[t.f.rel] then list[#list + 1] = t end end
        end
        Pic.page('##pics', w, h - 42 * ui.k, list, ui.fav and 'fav' or 'pics', function(t) return show(t.f.name) end, function(t)
            t.seen = now()
            if not t.tex and not t.bad and not fresh and GPU.dev then
                fresh = true
                if not t.kind and #m.items > 0 and t.f.ext ~= 'webp' then
                    Pic.huge = nil
                    local ok, p, S, pw, ph = pcall(Pic.pixels, t.f.path, 256)
                    t.kind = ok and Pic.kind(t.f, m, p, S, pw, ph) or nil
                    t.big = ok and max(pw, ph) > 1024
                    if Pic.huge then t.bad, t.why = true, L'слишком большая' end
                end
                if t.bad then
                elseif t.big and t.kind ~= 'site' then
                    local ok, tex, tw, th = pcall(Pic.small, t.f)
                    if ok then t.tex, t.own, t.w, t.h = tex, true, tw, th else t.bad = true; log(u8:decode(tostring(tex))) end
                elseif t.kind == 'site' or t.f.ext == 'webp' or #m.items == 0 then
                    local ok, tex, S, kind = pcall(Pic.texture, t.f, m)
                    if ok then t.tex, t.own, t.w, t.h, t.kind = tex, true, S, S, kind else t.bad, t.why = true, t.f.ext == 'webp' and L'webp: нужен png' or nil; log(u8:decode(tostring(tex))) end
                else
                    t.tex = imgui.CreateTextureFromFile(t.f.path)
                    if t.tex then t.w, t.h = picSize(t.tex) else t.bad = true end
                end
            end
            return t.tex, t.w, t.h
        end, {
            mark = function(t)
                return t.f == m.role.fist and t.f == m.role.site and L'фист и прицел' or t.f == m.role.fist and L'фист' or t.f == m.role.site and L'прицел' or nil, ui.pic == t
            end,
            pick = function(t) ui.pic = t end,
            fav = function(t) return m.fav[t.f.rel] end,
            flip = function(t)
                m.fav[t.f.rel] = not m.fav[t.f.rel] or nil
                Pic.save(m)
            end,
            empty = L'Любимых пока нет. Нажми на сердечко в углу картинки, и она появится здесь.',
        })
        Pic.bar(m, w)
    elseif #m.items == 0 then
        local at, draw = imgui.GetCursorScreenPos(), imgui.GetWindowDrawList()
        imgui.Dummy(V(w, h))
        draw:AddRectFilled(at, V(at.x + w, at.y + h), rgb(VIEWBG), 9 * ui.k)
        Lite.paint(draw, m.cat, nil, at.x, at.y + 10 * ui.k, w, h * 0.72)
        centered(draw, V(at.x, at.y + h * 0.72), w, h * 0.28, L'Моделей и текстур в моде нет')
    elseif ui.tab == 'tex' then
        if ui.err or not ui.sheet then
            local at, draw = imgui.GetCursorScreenPos(), imgui.GetWindowDrawList()
            imgui.Dummy(V(w, h))
            centered(draw, at, w, h, ui.err or L'Загрузка...')
        else
            Pic.page('##tex', w, h, ui.sheet, ui.sheet, function(t) return show(t.name) .. '  ' .. t.w .. 'x' .. t.h end, function(t)
                t.want = true
                return t.gpu, t.w, t.h
            end)
        end
    elseif cfg.lite then Lite.view(m, w, h)
    else modelView(w, h) end
end

local function itemList(m, w, h)
    local k, sel = ui.k, selection(m)
    local q = ffi.string(ui.find)
    local function found(it) return matches(itemTitle(it), q) or matches(it.name, q) end
    local a, b = 50 * k, 66 * k
    imgui.PushItemWidth(sel and w - a - b - 12 * k or -1)
    imgui.InputTextWithHint('##find', L'Найти в моде: ID или название', ui.find, 64)
    imgui.PopItemWidth()
    if sel then
        imgui.SameLine(nil, 6 * k)
        if button(L'Все##selall', a) then for _, it in ipairs(m.items) do if found(it) then sel[it.name] = true end end end
        if imgui.IsItemHovered() then imgui.SetTooltip(L'Отметить все модели, которые видны в списке') end
        imgui.SameLine(nil, 6 * k)
        if button(L'Снять##selnone', b) then for _, it in ipairs(m.items) do if found(it) then sel[it.name] = false end end end
        if imgui.IsItemHovered() then imgui.SetTooltip(L'Снять галочки со всех моделей, которые видны в списке') end
    end
    imgui.BeginChild('##items', V(0, h), false)
    local cols, rh, draw = 3, 22 * k, imgui.GetWindowDrawList()
    local cw, n = floor((imgui.GetContentRegionAvail().x - 6 * k * (cols - 1)) / cols), 0
    local left = sel and 25 * k or 5 * k
    for i, it in ipairs(m.items) do
        if found(it) then
            if n % cols ~= 0 then imgui.SameLine(nil, 6 * k) end
            n = n + 1
            local at = imgui.GetCursorScreenPos()
            local hit = imgui.Selectable('##it' .. i, ui.item == i, 0, V(cw, rh))
            local onBox = sel and imgui.GetIO().MousePos.x < at.x + left
            if hit and onBox then sel[it.name] = not sel[it.name]
            elseif hit then ui.goto_, ui.still = i, true end
            if ui.reveal and ui.item == i then imgui.SetScrollHereY(0.5); ui.reveal = nil end
            if imgui.IsItemVisible() then
                local on = not sel or sel[it.name]
                if sel then
                    local s = 16 * k
                    local p = V(at.x + 3 * k, at.y + (rh - s) / 2)
                    draw:AddRectFilled(p, V(p.x + s, p.y + s), rgb(on and ACCENT or 0x3A3C46), 4 * k)
                    if on then icon('check', p, s, s, s * 1.5, 0xFFFFFF) end
                end
                local title = fitText(itemTitle(it), cw - left - 3 * k)
                draw:AddText(V(at.x + left, at.y + (rh - imgui.CalcTextSize(title).y) / 2), rgb(on and 0xECECF0 or 0x9599A3), title)
            end
        end
    end
    imgui.EndChild()
end

local function titleRow(m, w)  -- название папки и карандаш; при правке поле ввода
    local k = ui.k
    if ui.name and ui.nameOf == m.name then
        local s = 34 * k
        if ui.nameNew then imgui.SetKeyboardFocusHere(); ui.nameNew = nil end
        imgui.PushItemWidth(w - 2 * s - 12 * k)
        imgui.PushStyleVarVec2(imgui.StyleVar.FramePadding, V(10 * k, (s - imgui.GetFontSize()) / 2))
        local save = imgui.InputText('##name', ui.name, 1024, imgui.InputTextFlags.EnterReturnsTrue)
        imgui.PopStyleVar()
        imgui.PopItemWidth()
        imgui.SameLine(nil, 6 * k)
        if iconButton('check', L'Сохранить (Enter)', GREEN, s) then save = true end
        imgui.SameLine(nil, 6 * k)
        if iconButton('close', L'Не менять (Esc)', nil, s) then ui.name = nil; return end
        if save then
            local ok, to = pcall(function() return u8:decode(ffi.string(ui.name)) end)
            to = ok and to:match('^%s*(.-)%s*$') or '?'
            if Mods.rename(m, to) then ui.name = nil end
        end
        return
    end
    local s = 30 * k
    imgui.PushFont(ui.big)
    imgui.TextUnformatted(fitText(m.title, w - s - 14 * k))
    imgui.PopFont()
    imgui.SameLine(nil, 10 * k)
    if iconButton('pencil', L'Переименовать папку мода', nil, s) then
        ui.name, ui.nameOf, ui.nameNew = imgui.new.char[1024](), m.name, true  -- русская буква занимает два байта
        imgui.StrCopy(ui.name, m.title)
    end
end

local function rightPart(w, h)
    local k, m = ui.k, ui.mod
    imgui.BeginChild('##right', V(w, h), false, imgui.WindowFlags.NoScrollbar + imgui.WindowFlags.NoScrollWithMouse)
    if not m then imgui.TextDisabled(L'Выбери мод слева'); imgui.EndChild(); return end
    local many = #m.items > 1
    local it = m.items[ui.item or 1]

    titleRow(m, w)

    local tabs = {}
    if it and it.model then tabs[#tabs + 1] = { 'model', L'Модель' } end
    if it then tabs[#tabs + 1] = { 'tex', L'Текстуры' } end
    if #m.sounds > 0 then tabs[#tabs + 1] = { 'snd', L'Звуки  ' .. #m.sounds } end
    if #m.pics > 0 then table.insert(tabs, Pic.gallery(m) and 1 or #tabs + 1, { 'pics', L'Картинки  ' .. #m.pics }) end
    for i, t in ipairs(tabs) do
        if i > 1 then imgui.SameLine(nil, 6 * k) end
        if button(t[2] .. '##tab' .. t[1], 0, 30 * k, ui.tab == t[1] and ACCENT or nil) then ui.tab, ui.err, ui.auto = t[1], nil, false end
    end
    if ui.tab == 'model' and it and cfg.lite then  -- вращать нечего
    elseif ui.tab == 'model' and it then
        local v = imgui.new.bool(cfg.spin)
        imgui.SameLine(w - 122 * k)
        if imgui.Checkbox(L'Вращать', v) then cfg.spin, ui.held = v[0], nil; saveCfg() end
    elseif ui.tab == 'snd' then
        local v = imgui.new.int(cfg.volume)
        imgui.SameLine(w - 190 * k)
        imgui.PushItemWidth(190 * k)
        if imgui.SliderInt('##volume', v, 0, 100, L'Громкость: %d') then cfg.volume = max(0, min(100, v[0])) end
        if imgui.IsItemDeactivatedAfterEdit() then saveCfg() end
        imgui.PopItemWidth()
    elseif ui.tab == 'pics' and #m.pics > 1 then Pic.filter(m, w)
    end

    local sel, picked, dirty = selection(m)
    local list = many and ui.tab ~= 'snd' and ui.tab ~= 'pics'
    local rest = (list and 176 or 0) * k + 154 * k
    viewArea(m, w, imgui.GetContentRegionAvail().y - rest)
    if list then
        local bw = 38 * k
        if button('<##prev', bw) then ui.goto_ = (ui.item - 2) % #m.items + 1 end
        imgui.SameLine(nil, 6 * k)
        if button('>##next', bw) then ui.goto_ = ui.item % #m.items + 1 end
        imgui.SameLine()
        imgui.AlignTextToFramePadding()
        imgui.TextUnformatted(fitText(itemTitle(m.items[ui.item]) .. '   (' .. ui.item .. L' из ' .. #m.items .. ')', w - (sel and 220 or 110) * k))
        if sel then
            imgui.SameLine(w - 112 * k)
            if button(L'Только эта##only', 112 * k) then for _, q in ipairs(m.items) do sel[q.name] = q == m.items[ui.item] end end
            if imgui.IsItemHovered() then imgui.SetTooltip(L'Оставить галочку только на этой модели') end
        end
        itemList(m, w, 88 * k)
    end

    imgui.SetCursorPosY(h - 146 * k)
    imgui.PushFont(ui.small)
    if dirty then wrapped(L'Отмечено ' .. picked .. L' из ' .. #m.items .. L'. Остальные останутся в папке мода, но работать не будут. Нажми кнопку ниже, чтобы применить.', GREEN, w)
    elseif m.restart then wrapped(L'ModLoader не смог сменить эти файлы на ходу. Перезапусти игру.', WARN)
    elseif m.by then  -- вместо этого мода (целиком или частью) в игре стоит другой
        local bw, y = 150 * k, imgui.GetCursorPosY()
        if m.on then
            wrapped((m.lost >= m.count and L'Полностью перекрыт' or L'Частично перекрыт (' .. m.lost .. L' из ' .. m.count .. ')') .. L' модом «' .. m.by.title .. L'»: у того выше приоритет.', WARN, w - bw - 12 * k)
        else wrapped(L'Выключен. Сейчас на его месте «' .. m.by.title .. L'».', 0x9599A3, w - bw - 12 * k) end
        imgui.SetCursorPos(V(w - bw, y))
        if button(L'Перейти к нему##jump', bw, 32 * k) then ui.jump = m.by end
        if imgui.IsItemHovered() then imgui.SetTooltip(L'Открыть мод, который сейчас действует: «' .. m.by.title .. L'»') end
    elseif m.code then wrapped(L'Внутри есть программа (.' .. m.code .. L'). ModLoader запускает её без проверки: включай, только если доверяешь автору этой программы (.' .. m.code .. ').', WARN)
    else imgui.TextDisabled(string.format(L'Файлов: %d,  %.1f МБ', #m.files, m.size / 1048576)) end
    imgui.PopFont()

    imgui.SetCursorPosY(h - 104 * k)
    local half = (w - 10 * k) / 2
    local part = picked < #m.items and ': ' .. picked .. L' из ' .. #m.items or ''
    local label = dirty and m.on and L'Применить' .. part or m.on and L'Выключить' or L'Включить' .. part
    if button(label .. '##sw', half, 42 * k, (dirty or not m.on) and GREEN or nil) then
        if dirty then Mods.choose(m, sel) else Mods.toggle(m, not m.on) end
    end
    imgui.SameLine()
    if button(L'Оставить только этот##solo', half, 42 * k) then if dirty then Mods.choose(m, sel, true) else Mods.solo(m) end end
    if imgui.IsItemHovered() then imgui.SetTooltip(L'Включит этот мод и выключит другие, которые меняют те же файлы.\nЕсли тот же файл есть в большой сборке, сборка останется, а этот мод встанет выше.') end

    if not ui.prioBusy then ui.prio = imgui.new.int(m.priority) end
    imgui.SetCursorPosY(h - 48 * k)
    local dw = 118 * k
    imgui.PushItemWidth(w - dw - 10 * k)
    imgui.SliderInt('##prio', ui.prio, 1, 100, L'Приоритет: %d')
    imgui.PopItemWidth()
    ui.prioBusy = imgui.IsItemActive()
    if imgui.IsItemDeactivatedAfterEdit() then
        local v = max(1, min(100, ui.prio[0]))
        if v ~= m.priority then Mods.setPriority(m, v) end
    end
    if imgui.IsItemHovered() and not ui.prioBusy then imgui.SetTooltip(L'Если два включённых мода меняют один файл, работает тот, у кого число больше') end
    imgui.SameLine()
    if button(L'Удалить##del', dw, 0, 0xC9372C) and not Mods.removing and not Mods.job then ui.del = m end
    if imgui.IsItemHovered() then imgui.SetTooltip(L'Убрать папку мода в Корзину. Сначала скрипт спросит подтверждение.') end
    imgui.EndChild()
end

local function confirmDelete(sw, sh)
    local k, m, f = ui.k, ui.del, imgui.WindowFlags
    if m and not ui.delOpen then imgui.OpenPopup('##delete'); ui.delOpen = true end
    imgui.SetNextWindowPos(V(sw / 2, sh / 2), imgui.Cond.Always, V(0.5, 0.5))
    imgui.SetNextWindowSize(V(440 * k, 0), imgui.Cond.Always)
    if imgui.BeginPopupModal('##delete', nil, f.NoTitleBar + f.NoResize + f.NoMove + f.AlwaysAutoResize) then
        if not m then imgui.CloseCurrentPopup()
        else
            imgui.PushFont(ui.big); imgui.TextUnformatted(L'Вы уверены?'); imgui.PopFont()
            wrapped(L'Мод «' .. m.title .. L'» будет удалён.', 0xECECF0)
            wrapped(string.format(L'Файлов: %d,  %.1f МБ. Папка уйдёт в Корзину Windows.', #m.files, m.size / 1048576), 0x9599A3)
            imgui.Dummy(V(0, 4 * k))
            local half = (imgui.GetContentRegionAvail().x - 10 * k) / 2
            local yes_ = button(L'Да##yes', half, 42 * k, 0xC9372C)
            imgui.SameLine()
            local no_ = button(L'Нет##no', half, 42 * k)
            if yes_ or no_ then ui.del = nil; imgui.CloseCurrentPopup() end
            if yes_ then Mods.remove(m) end
        end
        imgui.EndPopup()
    end
    if not ui.del then ui.delOpen = nil end
end

-- Страница настроек: по одной строке на настройку
local function setting(w, pic, title, about, control)
    local k, draw, at = ui.k, imgui.GetWindowDrawList(), imgui.GetCursorScreenPos()
    local x, y, h = imgui.GetCursorPosX(), imgui.GetCursorPosY(), 80 * ui.k
    local cw, left = 170 * k, 84 * k
    draw:AddRectFilled(at, V(at.x + w, at.y + h), rgb(CARD), 9 * k)
    Lite.paint(draw, pic, nil, at.x + 18 * k, at.y + 16 * k, 48 * k, 48 * k)
    imgui.PushFont(ui.head)
    draw:AddText(V(at.x + left, at.y + 14 * k), rgb(0xFFFFFF), fitText(title, w - cw - left - 36 * k))
    imgui.PopFont()
    imgui.PushFont(ui.note)
    draw:AddText(V(at.x + left, at.y + 43 * k), rgb(0xB9BDC8), fitText(about, w - cw - left - 36 * k))
    imgui.PopFont()
    imgui.SetCursorPos(V(x + w - cw - 18 * k, y + 20 * k))
    control(cw, 40 * k)
    imgui.SetCursorPos(V(x, y + h + 10 * k))
end

local function settingsPage(w)
    imgui.Dummy(V(0, 6 * ui.k))
    local calm = 0x474B58  -- кнопка заметнее самой строки
    setting(w, 'set_dir', L'Папка ModLoader', show(MLDIR), function(cw, ch)
        local at = imgui.GetCursorScreenPos()  -- той же ширины, что кнопки в других строках
        if button('##open_dir', cw, ch, calm) then Mods.explore(MLDIR) end
        local hot = imgui.IsItemHovered()
        icon('open', at, cw, ch, ch * 1.3, 0xFFFFFF)
        if hot then imgui.SetTooltip(L'Открыть папку в проводнике') end
    end)
    setting(w, 'set_key', L'Клавиша меню', ui.bind and L'Нажми новую клавишу. Esc оставит прежнюю' or L'Открывает и закрывает меню. Команда /mods работает всегда', function(cw, ch)
        if button((ui.bind and L'Нажми клавишу...' or keyName(cfg.key)) .. '##key', cw, ch, ui.bind and ACCENT or calm) then ui.bind = not ui.bind end
    end)
    local parked = Mods.parked()
    setting(w, 'set_off', L'Все моды', parked > 0 and L'Выключено модов: ' .. parked .. L'. Их можно вернуть одной кнопкой' or L'Выключает сразу всё. Потом те же моды можно вернуть одной кнопкой', function(cw, ch)
        if button((parked > 0 and L'Вернуть' or L'Выключить все') .. '##many', cw, ch, parked > 0 and GREEN or calm) then Mods.many(parked > 0) end
    end)
    setting(w, 'set_gun', L'Моды на оружие только у меня', L'У остальных игроков стандартное оружие, игра нагружается меньше', function(cw, ch)
        if button((cfg.mine and L'Включено' or L'Выключено') .. '##mine', cw, ch, cfg.mine and ACCENT or calm) then cfg.mine = not cfg.mine; saveCfg() end
    end)
    setting(w, 'set_pc', L'Режим для слабых ПК', L'Отключает отображение моделей в меню, вместо них будут иконки', function(cw, ch)
        if button((cfg.lite and L'Включено' or L'Выключено') .. '##lite', cw, ch, cfg.lite and ACCENT or calm) then cfg.lite = not cfg.lite; saveCfg() end
    end)
    setting(w, 'set_dev', L'Режим разработчика', L'Свои вкладки и перетаскивание модов между ними', function(cw, ch)
        if button((cfg.dev and L'Включено' or L'Выключено') .. '##dev', cw, ch, cfg.dev and ACCENT or calm) then cfg.dev = not cfg.dev; saveCfg() end
    end)
    setting(w, 'set_reset', L'Сброс настроек', L'Всё на этой странице станет как после установки', function(cw, ch)
        if button(L'Сбросить##reset', cw, ch, calm) then
            ui.ask = { title = L'Сбросить настройки?', text = L'Клавиша меню снова станет F9, режимы выключатся. Моды и любимое оружие не изменятся.', run = Tabs.resetAll,
                check = lfs.attributes(Tabs.file, 'mode') and L'Вернуть и стандартные вкладки' or nil }
        end
    end)
    -- внизу: автор слева, страница скрипта справа
    local site, k, draw = 'github.com/DenGI235/Modloader-Manager', ui.k, imgui.GetWindowDrawList()
    imgui.PushFont(ui.note)
    local x, y, at, size = imgui.GetCursorPosX(), imgui.GetCursorPosY() + 6 * k, imgui.GetCursorScreenPos(), imgui.CalcTextSize(site)
    draw:AddText(V(at.x + 18 * k, at.y + 6 * k), rgb(0xB9BDC8), L'Автор: ' .. 'DenGI235')
    imgui.SetCursorPos(V(x + w - size.x - 18 * k, y))
    if imgui.InvisibleButton('##site', size) and Mods.run('https://' .. site, nil, 1) <= 32 then Apply.say(L'Windows не открыла браузер', true) end
    local hot, a, b = imgui.IsItemHovered(), imgui.GetItemRectMin(), imgui.GetItemRectMax()
    draw:AddText(a, rgb(hot and 0xFFFFFF or 0xB9BDC8), site)
    draw:AddLine(V(a.x, b.y), b, rgb(hot and 0xFFFFFF or 0x474B58), 1)
    imgui.PopFont()
    if hot then imgui.SetMouseCursor(imgui.MouseCursor.Hand) end
end

local function window()
    local k, sw, sh = ui.k, getScreenResolution()
    local f = imgui.WindowFlags
    -- смена мода или модели из правой части: в том кадре её текстуры уже отданы на отрисовку, освобождать их можно только теперь
    local to = ui.jump and Mods.byName[ui.jump.name]
    if to then jumpTo(to)
    elseif ui.goto_ and ui.mod and ui.mod.items[ui.goto_] then
        pickItem(ui.goto_)
        if ui.still then ui.reveal = nil end  -- выбрали в самом списке: прокручивать его не надо
    end
    ui.jump, ui.goto_, ui.still = nil, nil, nil
    if ui.role then Pic.click() end
    Pic.trim()
    local ww, wh = min(1240 * k, sw - 20), min(800 * k, sh - 20)
    imgui.SetNextWindowPos(V(sw / 2, sh / 2), imgui.Cond.Appearing, V(0.5, 0.5))
    imgui.SetNextWindowSize(V(ww, wh), imgui.Cond.Always)
    imgui.Begin('##modmenu', nil, f.NoTitleBar + f.NoResize + f.NoCollapse + f.NoScrollbar + f.NoScrollWithMouse)
    imgui.PushFont(ui.body)

    imgui.PushFont(ui.big); imgui.TextUnformatted(ui.settings and L'Настройки' or L'Моды'); imgui.PopFont()
    imgui.SameLine(nil, 14 * k)
    local y = imgui.GetCursorPosY()
    imgui.SetCursorPosY(y + 5 * k)
    local fresh = Apply.text and (now() - Apply.at < 7 or Apply.wait)
    local status = INI.error or fresh and Apply.text or (L'включено ' .. (Mods.on or 0) .. L' из ' .. #Mods.list)
    local bad = INI.error or fresh and Apply.bad
    imgui.PushStyleColor(imgui.Col.Text, bad and C4(1, 0.71, 0.28, 1) or fresh and C4(0.24, 0.80, 0.50, 1) or C4(0.58, 0.60, 0.64, 1))
    imgui.TextUnformatted(fitText(status, ww - (ui.settings and 420 or 370) * k))
    imgui.PopStyleColor()

    local x = ww - 20 * k - 40 * k
    imgui.SameLine(x); imgui.SetCursorPosY(y)
    if iconButton('close', L'Закрыть') then open[0], ui.bind = false, nil end
    x = x - 48 * k
    imgui.SameLine(x); imgui.SetCursorPosY(y)
    if iconButton('gear', ui.settings and L'Вернуться к модам' or L'Настройки', ui.settings and ACCENT or nil) then ui.settings, ui.bind = not ui.settings, nil end
    x = x - 48 * k
    imgui.SameLine(x); imgui.SetCursorPosY(y)
    if iconButton('refresh', L'Обновить: заново просмотреть папку modloader') then ui.rescan = true end
    if INI.first and INI.text ~= INI.first then
        x = x - 48 * k
        imgui.SameLine(x); imgui.SetCursorPosY(y)
        if iconButton('undo', L'Вернуть всё: настройки модов станут такими, какими были при загрузке скрипта') then ui.undo = true end
    end

    if ui.settings then
        x = x - 48 * k
        imgui.SameLine(x); imgui.SetCursorPosY(y)
        L.flag()
        settingsPage(ww - 40 * k)
        Tabs.confirm(sw, sh)
        imgui.PopFont()
        imgui.End()
        return
    end
    if INI.ignoreAll then
        wrapped(L'Сейчас ModLoader не загружает ни одного мода (IgnoreAllMods).', WARN)
        imgui.SameLine()
        if button(L'Разрешить загрузку##allow', 0, 0, GREEN) and INI.ready() then
            for _, key in ipairs({ 'IgnoreAllMods', 'IgnoreAllFiles' }) do
                if INI.get(INI.sect('Config'), key) then INI.set(INI.sect('Config'), key, 'false') end
            end
            Apply.commit(Mods.list, L'Моды снова загружаются')
        end
    end
    local h = imgui.GetContentRegionAvail().y
    local rw = 470 * k
    local lw = ww - 40 * k - rw - 20 * k
    leftPart(lw, h)
    imgui.SameLine(nil, 20 * k)
    rightPart(rw, h)
    confirmDelete(sw, sh)
    Tabs.confirm(sw, sh)
    imgui.PopFont()
    imgui.End()
end

imgui.OnFrame(function() return open[0] and not isPauseMenuActive() end, before, window)

------------------------------------------------------------------------ события
local function forget(gone)  -- всё, что лежало в видеопамяти, больше не существует
    for _, m in ipairs(Mods.list) do m.thumb, m.icon = nil, nil end
    ui.model, ui.sheet, ui.target, ui.spun, ui.err, ui.job = nil, nil, nil, nil, nil, nil
    GPU.releaseAll()
    Lite.pics = {}
    Pic.lost()
    if gone then ui.pics, ui.pic = nil, nil end
end

-- Холст готовим заранее, а не при первом открытии меню: его создание тоже могло бы моргнуть
local ready = false
addEventHandler('onD3DPresent', function()
    if not ready or open[0] then return end
    if cfg.lite ~= (Lite.on or false) then Lite.flip() end
    if not cfg.lite then GPU.prepare(VIEWBG) end
end)
addEventHandler('onD3DDeviceLost', function() if GPU.dev then forget() end end)
addEventHandler('onScriptTerminate', function(s, quit)
    if s ~= thisScript() then return end
    if Own.used and not quit then Own.safe(Own.back) end
    if Apply.wait then Apply.delay(1000) end
    if GPU.dev then forget(true) end
    Sound.stop()
end)

local KEYS_OFF = { [0x01] = 1, [0x02] = 1, [0x0D] = 1, [0x20] = 1 }
addEventHandler('onWindowMessage', function(msg, key)
    if not open[0] or isPauseMenuActive() then return end
    if msg == 0x100 or msg == 0x104 then
        if ui.bind then
            if key ~= 0x1B and not KEYS_OFF[key] then cfg.key = key; saveCfg(); ui.bound = now() end
            ui.bind = nil
            ui.skipEsc = key == 0x1B
            consumeWindowMessage(true, true)
        elseif key == 0x1B then consumeWindowMessage(true, true) end
    elseif msg == 0x101 and key == 0x1B then
        consumeWindowMessage(true, true)
        if ui.skipEsc then ui.skipEsc = nil elseif ui.del then ui.del = nil elseif ui.ask then ui.ask = nil elseif ui.tabEdit then ui.tabEdit = nil elseif ui.name then ui.name = nil elseif ui.pageEdit then ui.pageEdit = nil elseif ui.book and ui.book.pageEdit then ui.book.pageEdit = nil elseif ui.settings then ui.settings = nil else open[0] = false end
    end
end)

local function toggleMenu()
    open[0] = not open[0]
    ui.del, ui.settings, ui.bind, ui.name, ui.pageEdit = nil, nil, nil, nil, nil
    ui.ask, ui.tabEdit, ui.drag = nil, nil, nil
    if open[0] then
        Apply.config()
        INI.load()
        Mods.scan()
        local m = ui.mod and Mods.byName[ui.mod.name]
        if not m then
            for _, q in ipairs(Mods.list) do if q.on and q.cat == 'weap' then m = q; break end end
            m = m or Mods.list[1]
        end
        if m and m ~= ui.mod then
            if ui.mod and ui.mod.name == m.name and ui.mod.sig == m.sig then ui.mod = m else pickMod(m) end
        end
    end
end

-- Чат и команды SA-MP доступны? Без SAMPFUNCS или с версией SA-MP, которую он не понимает, меню открывают клавишей
function Apply.samp()
    if not isSampLoaded or not isSampLoaded() or isSampfuncsLoaded and not isSampfuncsLoaded() then return false end
    local ok, ready_ = pcall(isSampAvailable)
    return ok and ready_ == true
end

-- Ускоритель LuaJIT в списках игры читает лишнее (см. word), поэтому всё, что ходит по её памяти, выполняется без него
if jit then
    for _, t in ipairs({ Apply, Own }) do for _, f in pairs(t) do if type(f) == 'function' then jit.off(f, true) end end end
    for _, f in ipairs({ geometry, has, texEach, method32, cstr }) do jit.off(f, true) end
end

local function typing()
    if not Apply.samp() then return false end
    return sampIsChatInputActive() or sampIsDialogActive() or (isSampfuncsConsoleActive and isSampfuncsConsoleActive())
end

function main()
    loadCfg()
    Tabs.load(); Mods.loadOff(); L.apply()
    ready = true
    local menu, stream, bank = Apply.fixWindows(), nil, nil
    for _ = 1, 600 do
        if stream == nil then stream = Apply.fixStream() end
        if bank == nil then bank = Apply.fixBank() end
        if stream ~= nil and bank ~= nil then break end
        wait(0)
    end
    log(u8:decode(menu and stream and bank and 'можно запускать второе окно игры'
        or string.format('второе окно игры: исправлено не всё (меню %s, диск %s, звуки %s)', tostring(menu), tostring(stream), tostring(bank))))
    local tuned = Apply.fixTuning()
    log(u8:decode(tuned and 'тюнинг машин защищён от перечитывания списков, починено деталей: ' .. tuned or 'тюнинг машин: другая версия игры, исправление не поставлено'))
    log(u8:decode(Apply.fixHud() and 'смена hud.txd на ходу исправлена' or 'смена hud.txd: другая версия ModLoader, исправление не нужно или не подходит'))
    local samp, came = isSampLoaded and isSampLoaded(), now()
    if samp and isSampfuncsLoaded and not isSampfuncsLoaded() then log(u8:decode('нет SAMPFUNCS: команды /mods не будет, меню открывается клавишей')); samp = false end
    local function command()  -- true: команда добавлена или уже не нужна
        if not samp then return true end
        if not Apply.samp() then return false end
        samp = false
        sampRegisterChatCommand('mods', function() ui.call = true end)
        return true
    end
    while not command() and now() - came < 60 do wait(100) end  -- дольше минуты сервер не ждём
    for _ = 1, 100 do if Apply.fixWatch() ~= nil then break end; wait(0) end
    log(u8:decode(Apply.watchFixed and 'слежение ModLoader за modloader.ini исправлено'
        or Apply.watchFixed == false and 'слежение ModLoader: другая версия, исправление не нужно или не подходит' or 'слежение ModLoader занято, исправление не поставлено'))
    log(u8:decode('готов: ' .. keyName(cfg.key) .. ' или /mods'))
    local seen = 0
    while true do
        wait(0)
        if samp and now() - came > 1 then came = now(); command() end
        local pressed = wasKeyPressed(cfg.key) and not (ui.bound and now() - ui.bound < 0.3) and not ui.bind
        if ui.call or (pressed and not isPauseMenuActive() and not typing() and not (open[0] and imgui.GetIO().WantTextInput)) then
            ui.call = nil
            toggleMenu()
        end
        Apply.step()
        Apply.animStep()
        Own.safe(Own.step)
        Pic.step()
        Mods.removeStep()
        Mods.jobStep()
        if Sound.now and (not open[0] or isPauseMenuActive()) then Sound.stop() end
        if open[0] then
            if ui.rescan or Mods.stale then
                ui.rescan, Mods.stale = nil, nil
                local name = ui.mod and ui.mod.name
                INI.text = nil; INI.load(); Mods.scan()
                local m = Mods.byName[name] or Mods.list[1]
                if m then pickMod(m) else clearView(); ui.mod = nil end
            end
            if ui.undo then
                ui.undo = nil
                if INI.ready() then
                    Mods.refresh()
                    INI.lines = INI.split(INI.first); INI.state()
                    local changed = {}  -- только те, что правда меняются: иначе закончившие работу скрипты других модов запустились бы заново
                    for _, m in ipairs(Mods.list) do if INI.enabled(m.name) ~= m.on or INI.priority(m.name) ~= m.priority then changed[#changed + 1] = m end end
                    Apply.commit(changed, L'Всё возвращено как было')
                    INI.text = nil; INI.load(); Mods.refresh()
                end
            end
            if now() - seen > 1 then  -- файл могли поменять из меню Esc или вручную
                seen = now()
                if lfs.attributes(MLINI, 'modification') ~= INI.stamp and INI.load() then Mods.refresh() end
            end
        end
    end
end
