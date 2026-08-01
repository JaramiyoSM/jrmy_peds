(() => {
    'use strict';

    const isNui = typeof GetParentResourceName !== 'undefined';
    const resourceName = isNui ? GetParentResourceName() : 'jrmy_peds';
    const $ = (selector, root = document) => root.querySelector(selector);
    const $$ = (selector, root = document) => Array.from(root.querySelectorAll(selector));

    const icons = {
        userPlus: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><line x1="19" x2="19" y1="8" y2="14"/><line x1="22" x2="16" y1="11" y2="11"/>',
        users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
        userRound: '<circle cx="12" cy="8" r="5"/><path d="M20 21a8 8 0 0 0-16 0"/>',
        pawPrint: '<circle cx="11" cy="4" r="2"/><circle cx="18" cy="8" r="2"/><circle cx="20" cy="16" r="2"/><path d="M9 10a5 5 0 0 1 6.8 7.5l-.4.6A4 4 0 0 1 12 20H9.5a4.5 4.5 0 0 1-3.6-7.2Z"/><circle cx="4" cy="10" r="2"/>',
        search: '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
        rotateCcw: '<path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/>',
        circleCheck: '<circle cx="12" cy="12" r="10"/><path d="m9 12 2 2 4-4"/>',
        sparkles: '<path d="M9.94 15.5A2 2 0 0 0 8.5 14.06l-6.14-1.58a.5.5 0 0 1 0-.96L8.5 9.94A2 2 0 0 0 9.94 8.5l1.58-6.14a.5.5 0 0 1 .96 0l1.58 6.14a2 2 0 0 0 1.44 1.44l6.14 1.58a.5.5 0 0 1 0 .96l-6.14 1.58a2 2 0 0 0-1.44 1.44l-1.58 6.14a.5.5 0 0 1-.96 0Z"/><path d="M20 3v4"/><path d="M22 5h-4"/>',
        volume2: '<path d="M11 5 6 9H2v6h4l5 4z"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/>',
        volumeX: '<path d="M11 5 6 9H2v6h4l5 4z"/><line x1="22" x2="16" y1="9" y2="15"/><line x1="16" x2="22" y1="9" y2="15"/>',
        x: '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
        refreshCw: '<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>',
        pencil: '<path d="M12 20h9"/><path d="M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4Z"/>',
        trash2: '<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/><line x1="10" x2="10" y1="11" y2="17"/><line x1="14" x2="14" y1="11" y2="17"/>',
        check: '<path d="m20 6-11 11-5-5"/>',
        triangleAlert: '<path d="m21.73 18-8-14a2 2 0 0 0-3.46 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"/><path d="M12 9v4"/><path d="M12 17h.01"/>',
        loaderCircle: '<path d="M21 12a9 9 0 1 1-6.22-8.56"/>',
        image: '<rect width="18" height="18" x="3" y="3" rx="2" ry="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.09-3.09a2 2 0 0 0-2.82 0L6 21"/>',
        chevronRight: '<path d="m9 18 6-6-6-6"/>',
        badgeCheck: '<path d="M3.85 8.62a4 4 0 0 1 4.77-4.77 4 4 0 0 1 6.76 0 4 4 0 0 1 4.77 4.77 4 4 0 0 1 0 6.76 4 4 0 0 1-4.77 4.77 4 4 0 0 1-6.76 0 4 4 0 0 1-4.77-4.77 4 4 0 0 1 0-6.76Z"/><path d="m9 12 2 2 4-4"/>',
    };

    const state = {
        strings: {},
        locale: 'es',
        mode: 'player',
        player: {},
        grants: [],
        admin: { players: [], assignments: [], stats: {} },
        pedFilter: 'all',
        assignmentFilter: 'all',
        pendingPed: null,
        editing: null,
        deleting: null,
        adminBusy: false,
        adminTimer: null,
        muted: false,
        lastFocus: null,
        activeLayer: null,
        petalsBuilt: false,
        visibilityGeneration: 0,
    };

    const svg = (name) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icons[name] || icons.sparkles}</svg>`;

    function paintIcons(root = document) {
        $$('[data-icon]', root).forEach((element) => {
            element.innerHTML = svg(element.dataset.icon);
        });
    }

    function tr(key, replacements = {}) {
        let value = state.strings[key] || key;
        Object.entries(replacements).forEach(([name, replacement]) => {
            value = value.replaceAll(`{${name}}`, String(replacement));
        });
        return value;
    }

    function applyTranslations() {
        $$('[data-i18n]').forEach((element) => {
            element.textContent = tr(element.dataset.i18n);
        });
        $$('[data-i18n-placeholder]').forEach((element) => {
            element.placeholder = tr(element.dataset.i18nPlaceholder);
        });
        $$('[data-i18n-aria-label]').forEach((element) => {
            element.setAttribute('aria-label', tr(element.dataset.i18nAriaLabel));
        });
        $('#closeButton').setAttribute('aria-label', tr('close'));
        $('#closeButton').title = tr('close');
        $('#refreshButton').setAttribute('aria-label', tr('refresh'));
        $('#refreshButton').title = tr('refresh');
        $$('.modal-close, .modal-backdrop').forEach((element) => {
            element.setAttribute('aria-label', tr('close'));
        });
        updateSoundButton();
    }

    function post(name, payload = {}) {
        if (!isNui) {
            return Promise.resolve({ accepted: true, preview: true });
        }
        return fetch(`https://${resourceName}/${name}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(payload),
        }).then((response) => response.json().catch(() => ({}))).catch(() => ({}));
    }

    let audioContext = null;
    let lastHover = 0;

    function audio() {
        if (!audioContext) {
            try {
                audioContext = new (window.AudioContext || window.webkitAudioContext)();
            } catch (error) {
                return null;
            }
        }
        if (audioContext.state === 'suspended') {
            audioContext.resume();
        }
        return audioContext;
    }

    function tone(frequency, duration, delay = 0, type = 'sine', volume = .04) {
        const context = audio();
        if (!context) {
            return;
        }
        const oscillator = context.createOscillator();
        const gain = context.createGain();
        const start = context.currentTime + delay;
        oscillator.type = type;
        oscillator.frequency.value = frequency;
        gain.gain.setValueAtTime(0, start);
        gain.gain.linearRampToValueAtTime(volume, start + .008);
        gain.gain.exponentialRampToValueAtTime(.0001, start + duration);
        oscillator.connect(gain);
        gain.connect(context.destination);
        oscillator.start(start);
        oscillator.stop(start + duration + .02);
    }

    const sounds = {
        hover() {
            const now = performance.now();
            if (now - lastHover < 45) {
                return;
            }
            lastHover = now;
            tone(1180, .05, 0, 'sine', .018);
        },
        click() {
            tone(560, .09, 0, 'triangle', .05);
            tone(840, .07, .01, 'sine', .03);
        },
        success() {
            [523, 659, 784, 1046].forEach((frequency, index) => tone(frequency, .16, index * .06, 'sine', .05));
        },
        error() {
            tone(240, .16, 0, 'triangle', .06);
            tone(180, .18, .07, 'sine', .05);
        },
        open() {
            [392, 523, 659, 880].forEach((frequency, index) => tone(frequency, .2, index * .05, 'sine', .04));
        },
        toggle() {
            tone(660, .07, 0, 'triangle', .045);
        },
    };

    function play(name) {
        if (!state.muted && sounds[name]) {
            sounds[name]();
        }
    }

    function updateSoundButton() {
        const button = $('#soundButton');
        button.innerHTML = svg(state.muted ? 'volumeX' : 'volume2');
        button.setAttribute('aria-label', tr(state.muted ? 'sound_off' : 'sound_on'));
        button.title = tr(state.muted ? 'sound_off' : 'sound_on');
    }

    function toast(message, kind = 'info') {
        const element = document.createElement('div');
        element.className = `toast toast--${kind}`;
        element.setAttribute('role', kind === 'error' ? 'alert' : 'status');
        const icon = document.createElement('span');
        icon.className = 'toast__icon';
        icon.innerHTML = svg(kind === 'error' ? 'triangleAlert' : kind === 'success' ? 'circleCheck' : 'sparkles');
        const text = document.createElement('span');
        text.textContent = message;
        element.append(icon, text);
        $('#toasts').appendChild(element);
        play(kind === 'error' ? 'error' : kind === 'success' ? 'success' : 'click');
        window.setTimeout(() => {
            element.classList.add('is-leaving');
            window.setTimeout(() => element.remove(), 270);
        }, 2600);
    }

    function buildPetals() {
        if (state.petalsBuilt) {
            return;
        }
        state.petalsBuilt = true;
        const box = $('#petals');
        for (let index = 0; index < 10; index += 1) {
            const petal = document.createElement('span');
            petal.className = 'petal';
            petal.style.left = `${4 + Math.random() * 92}%`;
            petal.style.animationDuration = `${9 + Math.random() * 9}s`;
            petal.style.animationDelay = `${-Math.random() * 12}s`;
            const size = 8 + Math.random() * 12;
            petal.style.width = `${size}px`;
            petal.style.height = `${size}px`;
            petal.style.opacity = String(.08 + Math.random() * .14);
            box.appendChild(petal);
        }
    }

    function safeImage(value) {
        return typeof value === 'string' && /^(https:\/\/|nui:\/\/)/i.test(value);
    }

    function imageElement(source, label, fallback = 'assets/jaramiyo-boot.webp') {
        const image = document.createElement('img');
        image.src = safeImage(source) ? source : fallback;
        image.alt = label || '';
        image.width = 800;
        image.height = 800;
        if (!safeImage(source)) {
            image.classList.add('is-fallback');
        }
        image.addEventListener('error', () => {
            if (!image.src.endsWith(fallback)) {
                image.src = fallback;
                image.classList.add('is-fallback');
            }
        }, { once: true });
        return image;
    }

    function renderHeader() {
        const isAdmin = state.mode === 'admin';
        $('#panelTitle').textContent = tr(isAdmin ? 'admin_title' : 'player_title');
        $('#panelSubtitle').textContent = tr(isAdmin ? 'admin_subtitle' : 'player_subtitle');
        $('#playerName').textContent = state.player.name || '';
        const badge = $('#modeBadge');
        badge.classList.toggle('is-admin', isAdmin);
        badge.textContent = isAdmin ? tr('admin_badge') : tr('available_badge', { count: state.grants.length });
        $('#playerView').classList.toggle('is-active', !isAdmin);
        $('#adminView').classList.toggle('is-active', isAdmin);
    }

    function makePedCard(grant, index) {
        const card = document.createElement('article');
        card.className = `ped-card${grant.selected ? ' is-selected' : ''}`;
        card.style.animationDelay = `${Math.min(index, 8) * 40}ms`;

        const visual = document.createElement('div');
        visual.className = 'ped-card__visual';
        visual.appendChild(imageElement(grant.image, grant.label));

        const kind = document.createElement('span');
        kind.className = 'ped-card__type';
        kind.textContent = tr(grant.kind === 'gta' ? 'gta' : 'custom');
        visual.appendChild(kind);

        if (grant.selected) {
            const active = document.createElement('span');
            active.className = 'ped-card__active';
            active.innerHTML = svg('circleCheck');
            const text = document.createElement('span');
            text.textContent = tr('active');
            active.appendChild(text);
            visual.appendChild(active);
        }

        const copy = document.createElement('div');
        copy.className = 'ped-card__copy';
        const name = document.createElement('h3');
        name.textContent = grant.label;
        name.title = grant.label;
        const model = document.createElement('code');
        model.className = 'ped-card__model';
        model.textContent = grant.model;
        model.title = grant.model;
        copy.append(name, model);

        const notes = document.createElement('p');
        notes.className = 'ped-card__notes';
        notes.textContent = grant.notes || tr('collection_hint');

        const footer = document.createElement('div');
        footer.className = 'ped-card__footer';
        const date = document.createElement('span');
        date.className = 'ped-card__date';
        date.textContent = grant.grantedDate ? `${tr('delivered')} · ${grant.grantedDate}` : tr('delivered');
        const button = document.createElement('button');
        button.type = 'button';
        button.className = `button ${grant.selected ? 'button--secondary' : 'button--primary'}`;
        const busy = state.pendingPed === grant.id;
        button.disabled = grant.selected || state.pendingPed !== null;
        button.innerHTML = `<span class="button__icon">${svg(busy ? 'loaderCircle' : grant.selected ? 'circleCheck' : 'sparkles')}</span><span></span>`;
        $('span:last-child', button).textContent = busy ? tr('applying') : grant.selected ? tr('active') : tr('use');
        if (busy) {
            button.classList.add('is-loading');
        }
        button.addEventListener('click', () => equipPed(grant.id));
        footer.append(date, button);

        card.append(visual, copy, notes, footer);
        return card;
    }

    function renderPeds() {
        const search = $('#pedSearch').value.trim().toLocaleLowerCase(state.locale);
        const grants = state.grants.filter((grant) => {
            const matchesFilter = state.pedFilter === 'all' || grant.kind === state.pedFilter;
            const haystack = `${grant.label} ${grant.model} ${grant.notes || ''}`.toLocaleLowerCase(state.locale);
            return matchesFilter && (!search || haystack.includes(search));
        });
        const grid = $('#pedGrid');
        grid.replaceChildren();
        $('#playerEmpty').hidden = state.grants.length !== 0;
        $('.collection-bar').hidden = state.grants.length === 0;
        if (state.grants.length === 0) {
            return;
        }
        if (grants.length === 0) {
            const empty = document.createElement('p');
            empty.className = 'list-empty';
            empty.textContent = tr('no_results');
            grid.appendChild(empty);
            return;
        }
        grants.forEach((grant, index) => grid.appendChild(makePedCard(grant, index)));
        $('#modeBadge').textContent = tr('available_badge', { count: state.grants.length });
    }

    function equipPed(id) {
        if (state.pendingPed !== null) {
            return;
        }
        state.pendingPed = id;
        renderPeds();
        play('click');
        post('equip', { id }).then((response) => {
            if (!response || response.accepted !== true) {
                state.pendingPed = null;
                renderPeds();
                toast(tr('operation_failed'), 'error');
            }
        });
    }

    function playerCountText(count) {
        return count === 1 ? tr('one_ped') : tr('peds_count', { count });
    }

    function renderOnlinePlayers() {
        const list = $('#onlineList');
        const search = $('#playerSearch').value.trim().toLocaleLowerCase(state.locale);
        const players = state.admin.players.filter((player) => !search || `${player.name} ${player.source}`.toLocaleLowerCase(state.locale).includes(search));
        list.replaceChildren();
        if (players.length === 0) {
            const empty = document.createElement('p');
            empty.className = 'list-empty';
            empty.textContent = tr('no_players');
            list.appendChild(empty);
            return;
        }
        players.forEach((player) => {
            const button = document.createElement('button');
            button.type = 'button';
            button.className = 'player-row';
            const avatar = document.createElement('span');
            avatar.className = 'player-row__avatar';
            avatar.innerHTML = svg('userRound');
            const copy = document.createElement('span');
            copy.className = 'player-row__copy';
            const name = document.createElement('strong');
            name.textContent = player.name;
            const id = document.createElement('small');
            id.textContent = tr('server_id', { id: player.source });
            copy.append(name, id);
            const count = document.createElement('span');
            count.className = 'player-row__count';
            count.textContent = String(player.count || 0);
            button.append(avatar, copy, count);
            button.addEventListener('click', () => openEditor(null, player.source));
            list.appendChild(button);
        });
    }

    function assignmentMatches(assignment, search) {
        const filterMatches = state.assignmentFilter === 'all'
            || (state.assignmentFilter === 'online' && assignment.online)
            || (state.assignmentFilter === 'selected' && assignment.selected);
        const haystack = `${assignment.ownerName} ${assignment.label} ${assignment.model} ${assignment.notes || ''}`.toLocaleLowerCase(state.locale);
        return filterMatches && (!search || haystack.includes(search));
    }

    function makeRowAction(iconName, label, danger = false) {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = `row-action${danger ? ' row-action--danger' : ''}`;
        button.innerHTML = svg(iconName);
        button.setAttribute('aria-label', label);
        button.title = label;
        return button;
    }

    function makeAssignmentRow(assignment, index) {
        const row = document.createElement('article');
        row.className = `assignment-row${assignment.selected ? ' is-selected' : ''}`;
        row.style.animationDelay = `${Math.min(index, 8) * 35}ms`;
        const top = document.createElement('div');
        top.className = 'assignment-row__top';
        const identity = document.createElement('div');
        identity.className = 'assignment-row__identity';
        const thumb = document.createElement('div');
        thumb.className = 'assignment-row__thumb';
        thumb.appendChild(imageElement(assignment.image, assignment.label, 'assets/jaramiyo-avatar.webp'));
        const title = document.createElement('div');
        title.className = 'assignment-row__title';
        const label = document.createElement('strong');
        label.textContent = assignment.label;
        const owner = document.createElement('small');
        owner.textContent = assignment.ownerName;
        title.append(label, owner);
        identity.append(thumb, title);
        const actions = document.createElement('div');
        actions.className = 'assignment-row__actions';
        const edit = makeRowAction('pencil', tr('edit'));
        edit.addEventListener('click', () => openEditor(assignment));
        const remove = makeRowAction('trash2', tr('remove'), true);
        remove.addEventListener('click', () => openConfirm(assignment));
        actions.append(edit, remove);
        top.append(identity, actions);

        const meta = document.createElement('div');
        meta.className = 'assignment-row__meta';
        const model = document.createElement('span');
        model.className = 'meta-pill';
        model.textContent = assignment.model;
        model.title = assignment.model;
        const kind = document.createElement('span');
        kind.className = 'meta-pill';
        kind.textContent = tr(assignment.kind === 'gta' ? 'gta' : 'custom');
        const connection = document.createElement('span');
        connection.className = `meta-pill ${assignment.online ? 'meta-pill--online' : 'meta-pill--offline'}`;
        connection.textContent = assignment.online ? tr('server_id', { id: assignment.source }) : tr('offline');
        meta.append(model, kind, connection);
        if (assignment.selected) {
            const selected = document.createElement('span');
            selected.className = 'meta-pill meta-pill--selected';
            selected.textContent = tr('selected');
            meta.appendChild(selected);
        }
        const date = document.createElement('span');
        date.className = 'assignment-row__date';
        date.textContent = assignment.grantedDate || '';
        meta.appendChild(date);
        row.append(top, meta);
        return row;
    }

    function renderAssignments() {
        const list = $('#assignmentList');
        const search = $('#assignmentSearch').value.trim().toLocaleLowerCase(state.locale);
        const assignments = state.admin.assignments.filter((assignment) => assignmentMatches(assignment, search));
        list.replaceChildren();
        $('#adminEmpty').hidden = state.admin.assignments.length !== 0;
        if (state.admin.assignments.length === 0) {
            return;
        }
        if (assignments.length === 0) {
            const empty = document.createElement('p');
            empty.className = 'list-empty';
            empty.textContent = tr('no_results');
            list.appendChild(empty);
            return;
        }
        assignments.forEach((assignment, index) => list.appendChild(makeAssignmentRow(assignment, index)));
    }

    function renderAdmin() {
        const stats = state.admin.stats || {};
        $('#statPlayers').textContent = String(stats.players || 0);
        $('#statPeds').textContent = String(stats.peds || 0);
        $('#statSelected').textContent = String(stats.selected || 0);
        $('#refreshButton').classList.remove('is-spinning');
        $('#refreshButton').innerHTML = svg('refreshCw');
        renderOnlinePlayers();
        renderAssignments();
    }

    function populateTargets(selectedSource = null) {
        const select = $('#targetSelect');
        select.replaceChildren();
        const placeholder = document.createElement('option');
        placeholder.value = '';
        placeholder.disabled = true;
        placeholder.selected = selectedSource === null;
        placeholder.textContent = tr('recipient_hint');
        select.appendChild(placeholder);
        state.admin.players.forEach((player) => {
            const option = document.createElement('option');
            option.value = player.token || '';
            option.dataset.source = String(player.source);
            option.textContent = `${player.name} · ${tr('server_id', { id: player.source })} · ${playerCountText(player.count || 0)}`;
            option.selected = Number(selectedSource) === Number(player.source);
            select.appendChild(option);
        });
    }

    function setPreviewImage(value) {
        const image = $('#previewImage');
        image.src = safeImage(value) ? value : 'assets/jaramiyo-boot.webp';
        image.classList.toggle('is-fallback', !safeImage(value));
    }

    function updatePreview() {
        const label = $('#labelInput').value.trim();
        const model = $('#modelInput').value.trim();
        const kind = $('input[name="pedKind"]:checked').value;
        $('#previewLabel').textContent = label || tr('visible_name_placeholder');
        $('#previewModel').textContent = model || tr('model_placeholder');
        $('#previewKind').textContent = tr(kind === 'gta' ? 'gta' : 'custom');
        setPreviewImage($('#imageInput').value.trim());
    }

    function updateSegment() {
        $$('.segment__option').forEach((option) => {
            option.classList.toggle('is-active', $('input', option).checked);
        });
        updatePreview();
        play('toggle');
    }

    function showLayer(layer, modal, focusSelector) {
        state.lastFocus = document.activeElement;
        state.activeLayer = layer;
        $('#panel').setAttribute('inert', '');
        $('#panel').setAttribute('aria-hidden', 'true');
        layer.classList.add('is-open');
        layer.setAttribute('aria-hidden', 'false');
        window.setTimeout(() => {
            const target = focusSelector ? $(focusSelector, modal) : null;
            (target || modal).focus();
        }, 30);
    }

    function hideLayer(layer) {
        layer.classList.remove('is-open');
        layer.setAttribute('aria-hidden', 'true');
        $('#panel').removeAttribute('inert');
        $('#panel').removeAttribute('aria-hidden');
        if (state.activeLayer === layer) {
            state.activeLayer = null;
        }
        if (state.lastFocus && document.contains(state.lastFocus)) {
            state.lastFocus.focus();
        }
    }

    function setAdminBusy(busy, operation = 'save') {
        if (state.adminTimer) {
            window.clearTimeout(state.adminTimer);
            state.adminTimer = null;
        }
        state.adminBusy = busy;
        const saveButton = $('#saveButton');
        const deleteButton = $('#confirmDeleteButton');
        saveButton.disabled = busy;
        deleteButton.disabled = busy;
        if (operation === 'save') {
            const icon = $('.button__icon', saveButton);
            icon.innerHTML = svg(busy ? 'loaderCircle' : 'check');
            saveButton.classList.toggle('is-loading', busy);
            $('#saveButtonText').textContent = busy ? tr(state.editing ? 'loading' : 'validating') : tr(state.editing ? 'save' : 'deliver');
        }
        if (operation === 'delete') {
            const icon = $('.button__icon', deleteButton);
            icon.innerHTML = svg(busy ? 'loaderCircle' : 'trash2');
            deleteButton.classList.toggle('is-loading', busy);
        }
        if (busy) {
            state.adminTimer = window.setTimeout(() => {
                state.adminTimer = null;
                setAdminBusy(false, operation);
                toast(tr('operation_failed'), 'error');
            }, 20000);
        }
    }

    function openEditor(assignment = null, targetSource = null) {
        if (state.adminBusy) {
            return;
        }
        state.editing = assignment;
        $('#editorForm').reset();
        populateTargets(targetSource);
        $('#targetField').hidden = assignment !== null;
        $('#targetSelect').disabled = assignment !== null;
        $('#modelInput').disabled = assignment !== null;
        $('#modelHint').hidden = assignment !== null;
        $('#editorTitle').textContent = tr(assignment ? 'edit_title' : 'grant_title');
        $('#saveButtonText').textContent = tr(assignment ? 'save' : 'deliver');
        if (assignment) {
            $('#labelInput').value = assignment.label || '';
            $('#modelInput').value = assignment.model || '';
            $('#imageInput').value = assignment.image || '';
            $('#notesInput').value = assignment.notes || '';
            const kind = $(`input[name="pedKind"][value="${assignment.kind === 'gta' ? 'gta' : 'custom'}"]`);
            kind.checked = true;
        }
        $$('.segment__option').forEach((option) => option.classList.toggle('is-active', $('input', option).checked));
        setAdminBusy(false, 'save');
        updatePreview();
        showLayer($('#editorLayer'), $('#editorModal'), assignment ? '#labelInput' : '#targetSelect');
        play('click');
    }

    function closeEditor() {
        if (!state.adminBusy) {
            hideLayer($('#editorLayer'));
            state.editing = null;
        }
    }

    function openConfirm(assignment) {
        if (state.adminBusy) {
            return;
        }
        state.deleting = assignment;
        $('#confirmText').textContent = tr('delete_text', {
            name: assignment.ownerName,
            label: assignment.label,
            model: assignment.model,
        });
        setAdminBusy(false, 'delete');
        showLayer($('#confirmLayer'), $('#confirmModal'), '#confirmDeleteButton');
        play('click');
    }

    function closeConfirm() {
        if (!state.adminBusy) {
            hideLayer($('#confirmLayer'));
            state.deleting = null;
        }
    }

    function submitEditor(event) {
        event.preventDefault();
        if (state.adminBusy) {
            return;
        }
        const label = $('#labelInput').value.trim();
        const model = $('#modelInput').value.trim();
        const targetToken = $('#targetSelect').value;
        const image = $('#imageInput').value.trim();
        if (!label || (!state.editing && (!targetToken || !model))) {
            toast(tr('required_fields'), 'error');
            return;
        }
        if (image && !safeImage(image)) {
            toast(tr('invalid_image'), 'error');
            return;
        }
        const payload = {
            id: state.editing ? state.editing.id : null,
            targetToken: state.editing ? null : targetToken,
            model: state.editing ? null : model,
            label,
            kind: $('input[name="pedKind"]:checked').value,
            image,
            notes: $('#notesInput').value.trim(),
        };
        setAdminBusy(true, 'save');
        post('adminSave', payload).then((response) => {
            if (!response || response.accepted !== true) {
                setAdminBusy(false, 'save');
                toast(tr('operation_failed'), 'error');
            }
        });
    }

    function confirmDelete() {
        if (!state.deleting || state.adminBusy) {
            return;
        }
        setAdminBusy(true, 'delete');
        post('adminDelete', { id: state.deleting.id }).then((response) => {
            if (!response || response.accepted !== true) {
                setAdminBusy(false, 'delete');
                toast(tr('operation_failed'), 'error');
            }
        });
    }

    function open(payload, options = {}) {
        if (!payload || (payload.mode !== 'player' && payload.mode !== 'admin')) {
            return;
        }
        state.strings = payload.strings || {};
        state.locale = payload.locale === 'en' ? 'en' : 'es';
        state.mode = payload.mode;
        state.player = payload.player || {};
        state.grants = Array.isArray(payload.grants) ? payload.grants : [];
        state.admin = payload.admin || state.admin;
        state.pendingPed = null;
        document.documentElement.lang = state.locale;
        applyTranslations();
        renderHeader();
        if (state.mode === 'player') {
            renderPeds();
        } else {
            renderAdmin();
        }
        buildPetals();
        paintIcons();
        const app = $('#app');
        const generation = ++state.visibilityGeneration;
        app.hidden = false;
        app.classList.remove('is-closing');
        app.classList.add('is-open');
        app.setAttribute('aria-hidden', 'false');
        state.lastFocus = document.activeElement;
        window.setTimeout(() => {
            if (generation === state.visibilityGeneration && app.classList.contains('is-open')) {
                $('#panel').focus();
            }
        }, 40);
        play('open');
        void options;
    }

    function resetApp() {
        const app = $('#app');
        state.visibilityGeneration += 1;
        if (state.adminTimer) {
            window.clearTimeout(state.adminTimer);
            state.adminTimer = null;
        }
        state.pendingPed = null;
        state.adminBusy = false;
        state.editing = null;
        state.deleting = null;
        state.activeLayer = null;
        state.lastFocus = null;
        app.classList.remove('is-open', 'is-closing');
        app.setAttribute('aria-hidden', 'true');
        app.hidden = true;
        $('#panel').removeAttribute('inert');
        $('#panel').removeAttribute('aria-hidden');
        $$('.modal-layer').forEach((layer) => {
            layer.classList.remove('is-open');
            layer.setAttribute('aria-hidden', 'true');
        });
        $('#toasts').replaceChildren();
    }

    function hideApp(sendClose = false, immediate = false) {
        const app = $('#app');
        if (immediate) {
            resetApp();
        } else if (app.classList.contains('is-open') && !app.classList.contains('is-closing')) {
            if (state.activeLayer) {
                hideLayer(state.activeLayer);
            }
            const generation = ++state.visibilityGeneration;
            app.classList.add('is-closing');
            window.setTimeout(() => {
                if (generation === state.visibilityGeneration) {
                    resetApp();
                }
            }, 280);
        }
        if (sendClose) {
            post('close');
        }
    }

    function trapFocus(event) {
        const scope = state.activeLayer
            ? $('.modal', state.activeLayer)
            : $('#panel');
        if (!scope) {
            return;
        }
        const focusable = $$('button:not(:disabled):not([hidden]), input:not(:disabled):not([hidden]), select:not(:disabled):not([hidden]), textarea:not(:disabled):not([hidden]), [tabindex]:not([tabindex="-1"]):not([hidden])', scope)
            .filter((element) => element.offsetParent !== null);
        if (focusable.length === 0) {
            event.preventDefault();
            scope.focus();
            return;
        }
        const first = focusable[0];
        const last = focusable[focusable.length - 1];
        if (event.shiftKey && document.activeElement === first) {
            event.preventDefault();
            last.focus();
        } else if (!event.shiftKey && document.activeElement === last) {
            event.preventDefault();
            first.focus();
        }
    }

    function handleMessage(event) {
        const message = event.data || {};
        if (message.action === 'open') {
            open(message.payload, message.options);
        } else if (message.action === 'close') {
            hideApp(false, message.immediate === true);
        } else if (message.action === 'reset') {
            resetApp();
        } else if (message.action === 'toast') {
            toast(message.message || tr('operation_failed'), message.kind || 'info');
        } else if (message.action === 'playerData' && message.payload) {
            state.grants = Array.isArray(message.payload.grants) ? message.payload.grants : [];
            state.player = message.payload.player || state.player;
            renderHeader();
            renderPeds();
        } else if (message.action === 'adminData' && message.data) {
            state.admin = message.data;
            renderAdmin();
        } else if (message.action === 'adminResult') {
            if (message.operation === 'refresh') {
                $('#refreshButton').classList.remove('is-spinning');
                $('#refreshButton').innerHTML = svg('refreshCw');
            } else {
                setAdminBusy(false, message.operation);
            }
            if (message.ok && message.operation === 'save') {
                hideLayer($('#editorLayer'));
                state.editing = null;
            } else if (message.ok && message.operation === 'delete') {
                hideLayer($('#confirmLayer'));
                state.deleting = null;
            }
        } else if (message.action === 'applyPending') {
            state.pendingPed = Number(message.id);
            renderPeds();
        } else if (message.action === 'applyResult') {
            const id = Number(message.id);
            state.pendingPed = null;
            if (message.ok) {
                state.grants.forEach((grant) => {
                    grant.selected = grant.id === id;
                });
            }
            renderPeds();
        } else if (message.action === 'restoreResult') {
            state.pendingPed = null;
            if (message.ok) {
                state.grants.forEach((grant) => {
                    grant.selected = false;
                });
            }
            renderPeds();
        } else if (message.action === 'stateLost') {
            state.pendingPed = null;
            state.grants.forEach((grant) => {
                grant.selected = false;
            });
            renderPeds();
        }
    }

    resetApp();
    window.addEventListener('message', handleMessage);

    document.addEventListener('DOMContentLoaded', () => {
        try {
            state.muted = localStorage.getItem('jrmy_peds_muted') === '1';
        } catch (error) {
            state.muted = false;
        }
        paintIcons();
        updateSoundButton();
        $('#closeButton').addEventListener('click', () => hideApp(true));
        $('#soundButton').addEventListener('click', () => {
            state.muted = !state.muted;
            try {
                localStorage.setItem('jrmy_peds_muted', state.muted ? '1' : '0');
            } catch (error) {
                void error;
            }
            updateSoundButton();
            if (!state.muted) {
                play('toggle');
            }
        });
        $('#restoreButton').addEventListener('click', () => {
            if (state.pendingPed !== null) {
                return;
            }
            state.pendingPed = -1;
            renderPeds();
            post('restore').then((response) => {
                if (!response || response.accepted !== true) {
                    state.pendingPed = null;
                    renderPeds();
                    toast(tr('operation_failed'), 'error');
                }
            });
        });
        $('#pedSearch').addEventListener('input', renderPeds);
        $('#playerSearch').addEventListener('input', renderOnlinePlayers);
        $('#assignmentSearch').addEventListener('input', renderAssignments);
        $$('#pedFilters .chip').forEach((button) => button.addEventListener('click', () => {
            state.pedFilter = button.dataset.filter;
            $$('#pedFilters .chip').forEach((item) => {
                const selected = item === button;
                item.classList.toggle('is-active', selected);
                item.setAttribute('aria-pressed', String(selected));
            });
            renderPeds();
            play('toggle');
        }));
        $$('#assignmentFilters .chip').forEach((button) => button.addEventListener('click', () => {
            state.assignmentFilter = button.dataset.filter;
            $$('#assignmentFilters .chip').forEach((item) => {
                const selected = item === button;
                item.classList.toggle('is-active', selected);
                item.setAttribute('aria-pressed', String(selected));
            });
            renderAssignments();
            play('toggle');
        }));
        $('#newGrantButton').addEventListener('click', () => openEditor());
        $('#refreshButton').addEventListener('click', () => {
            const button = $('#refreshButton');
            button.classList.add('is-spinning');
            button.innerHTML = svg('refreshCw');
            post('adminRefresh');
            play('click');
        });
        $('#editorForm').addEventListener('submit', submitEditor);
        $$('.modal-close, .modal-cancel', $('#editorLayer')).forEach((button) => button.addEventListener('click', closeEditor));
        $('.modal-backdrop', $('#editorLayer')).addEventListener('click', closeEditor);
        $$('.confirm-cancel', $('#confirmLayer')).forEach((button) => button.addEventListener('click', closeConfirm));
        $('.modal-backdrop', $('#confirmLayer')).addEventListener('click', closeConfirm);
        $('#confirmDeleteButton').addEventListener('click', confirmDelete);
        $$('input[name="pedKind"]').forEach((input) => input.addEventListener('change', updateSegment));
        ['labelInput', 'modelInput', 'imageInput'].forEach((id) => $(`#${id}`).addEventListener('input', updatePreview));
        $('#previewImage').addEventListener('error', () => {
            $('#previewImage').src = 'assets/jaramiyo-boot.webp';
            $('#previewImage').classList.add('is-fallback');
        });
        document.addEventListener('keydown', (event) => {
            if (!$('#app').classList.contains('is-open')) {
                return;
            }
            if (event.key === 'Tab') {
                trapFocus(event);
            }
            if (event.key === 'Escape') {
                if ($('#confirmLayer').classList.contains('is-open')) {
                    closeConfirm();
                } else if ($('#editorLayer').classList.contains('is-open')) {
                    closeEditor();
                } else {
                    hideApp(true);
                }
            }
        });
        document.addEventListener('pointerover', (event) => {
            if (event.target.closest('button, input, select, textarea, .ped-card')) {
                play('hover');
            }
        });
        post('ready');
    });

    window.jrmyPedsPreview = open;
})();
