fx_version 'cerulean'
game 'gta5'

name 'jrmy_peds'
author 'Jaramiyo'
description 'Gestor persistente de peds para Qbox, QBCore y ESX.'
version '1.0.0'

shared_scripts {
    'config.lua',
    'locales/*.lua',
    'shared/bridge.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}

client_scripts {
    'client/main.lua',
}

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/app.js',
    'html/assets/*',
    'html/fonts/*',
}

dependency 'oxmysql'
