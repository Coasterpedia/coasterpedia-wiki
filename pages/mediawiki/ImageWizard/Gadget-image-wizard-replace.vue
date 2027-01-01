<template>
	<!-- The list is long, so a drop anywhere on it counts, not only on the box. -->
	<div class="iw-root iw-replace" @dragover.prevent="dragOver = true" @dragleave="onLeave" @drop.prevent="onDrop">
		<p v-if="loading">Finding the small Flickr photos…</p>
		<cdx-message v-else-if="loadError" type="error" inline>
			We couldn’t load the list. <button type="button" class="iw-linkbtn" @click="load">Try again</button>
		</cdx-message>
		<p v-else-if="!rows.length">There are no small Flickr photos left to replace.</p>

		<template v-else>
			<div class="iw-replace__drop">
				<p class="iw-replace__count" role="status">
					{{ left === 1 ? '1 photo needs' : left + ' photos need' }} replacing.{{ doneCount ? ' You’ve replaced ' + doneCount + '.' : '' }}
				</p>
				<label
					class="iw-dropzone iw-dropzone--compact"
					:class="{ 'iw-dropzone--over': dragOver }"
				>
					<cdx-icon :icon="cdxIconUpload" class="iw-dropzone__icon"></cdx-icon>
					<span class="iw-dropzone__text">Drop downloaded photos anywhere on this list, or click here to choose them</span>
					<input type="file" accept="image/*" multiple class="iw-dropzone__input" @change="onPick">
				</label>
				<div v-if="batch.total" class="iw-progress">
					<span class="iw-progress__text">Replacing {{ batch.done }} of {{ batch.total }}…</span>
					<cdx-progress-bar aria-label="Replacing photos" inline></cdx-progress-bar>
				</div>
				<cdx-message v-if="problems.length" type="warning" inline>
					<p>We didn’t replace these:</p>
					<ul class="iw-dupe-list">
						<li v-for="( s, i ) in problems" :key="i">{{ s.name }}: {{ s.message }}</li>
					</ul>
				</cdx-message>
			</div>

			<ul class="iw-queue__list">
				<li v-for="r in rows" :key="r.title" class="iw-queue__item iw-originals__item">
					<img :src="r.thumb" class="iw-queue__thumb" alt="" loading="lazy">
					<div class="iw-originals__what">
						<a :href="pageUrl( r.title )" target="_blank" class="iw-originals__name">{{ r.title.replace( /^[^:]+:/, '' ) }}</a>
						<span class="iw-originals__note" :class="{ 'iw-originals__note--error': r.state === 'error' }">{{ noteFor( r ) }}</span>
					</div>
					<a v-if="r.state !== 'done'" :href="r.page" target="_blank" rel="noopener" @click="r.opened = true" @auxclick="r.opened = true">Open on Flickr</a>
				</li>
			</ul>
		</template>
	</div>
</template>

<script>
// Replaces the small copies Flickr sent us, for files already on the wiki. Drop
// a pile of Flickr downloads and each goes to its file by the photo id in its
// name (image-wizard-flickr.js). A replaced row stays where it is, so the list
// doesn't move under someone working down it.
const { defineComponent, ref, reactive, computed, onMounted, onBeforeUnmount } = require( 'vue' );
const { CdxIcon, CdxMessage, CdxProgressBar } = require( '@wikimedia/codex' );
const { cdxIconUpload } = require( './icons.json' );
const api = require( './image-wizard-api.js' );
const flickr = require( './image-wizard-flickr.js' );

module.exports = exports = defineComponent( {
	name: 'ImageWizardReplace',
	components: { CdxIcon, CdxMessage, CdxProgressBar },

	setup() {
		const loading   = ref( true );
		const loadError = ref( false );
		const rows      = ref( [] );
		const problems  = ref( [] );
		const dragOver  = ref( false );
		const batch     = reactive( { done: 0, total: 0 } );

		const doneCount = computed( () => rows.value.filter( ( r ) => r.state === 'done' && !r.already ).length );
		const left      = computed( () => rows.value.filter( ( r ) => r.state !== 'done' ).length );

		function load() {
			loading.value = true;
			loadError.value = false;
			return flickr.smallWikiFiles().then( function ( found ) {
				rows.value = found.map( ( r ) => Object.assign( { state: null, opened: false }, r ) );
				loading.value = false;
			}, function () {
				loadError.value = true;
				loading.value = false;
			} );
		}

		async function addFiles( list ) {
			const files = Array.prototype.slice.call( list || [] );
			if ( !files.length ) { return; }
			const waiting = rows.value.filter( ( r ) => r.state !== 'done' && r.state !== 'working' );
			const m = flickr.matchDownloads( files, waiting, ( r ) => r.page );
			if ( !batch.total ) { problems.value = []; }
			problems.value = problems.value.concat( m.strays );
			batch.total += m.pairs.length;
			m.pairs.forEach( function ( p ) { p.photo.state = 'working'; } );
			await api.runPool( m.pairs, api.CONCURRENCY, async function ( p ) {
				const row = p.photo;
				try {
					const r = await flickr.replaceWikiFile( p.file, row );
					Object.assign( row, { state: 'done', width: r.width, height: r.height, turned: !!r.turned, already: !!r.already, original: !!r.original } );
				} catch ( e ) {
					Object.assign( row, { state: 'error', message: String( ( e && e.message ) || e ) } );
					problems.value.push( { name: row.title.replace( /^[^:]+:/, '' ), message: row.message } );
				}
				batch.done += 1;
			} );
			// Several drops can overlap; the last one to finish clears the line.
			if ( batch.done === batch.total ) { batch.done = batch.total = 0; }
		}
		// Crossing from one row to the next is a leave too; only a real exit counts.
		function onLeave( e ) { if ( !e.currentTarget.contains( e.relatedTarget ) ) { dragOver.value = false; } }
		function onDrop( e ) { dragOver.value = false; return addFiles( e.dataTransfer && e.dataTransfer.files ); }
		function onPick( e ) { const p = addFiles( e.target.files ); e.target.value = ''; return p; }

		function noteFor( r ) {
			const size = r.width + ' × ' + r.height;
			if ( r.state === 'working' ) { return 'Replacing…'; }
			if ( r.state === 'error' ) { return r.message; }
			if ( r.original ) { return 'This is already the original, ' + size + '.'; }
			if ( r.state === 'done' ) {
				return ( r.already ? 'Someone has already replaced this, ' : 'Replaced, ' ) + size + '.' +
					( r.turned ? ' It’s on its side, so turn it with Rotate 90° on its file page.' : '' );
			}
			return size + ( r.opened ? '. You’ve opened this one.' : '' );
		}
		function pageUrl( title ) { return mw.util.getUrl( title ); }

		function beforeUnload( e ) {
			if ( batch.total ) { e.preventDefault(); e.returnValue = ''; }
		}
		onMounted( function () { load(); window.addEventListener( 'beforeunload', beforeUnload ); } );
		onBeforeUnmount( () => window.removeEventListener( 'beforeunload', beforeUnload ) );

		return { loading, loadError, rows, problems, dragOver, batch, doneCount, left, load, addFiles, onLeave, onDrop, onPick, noteFor, pageUrl, cdxIconUpload };
	}
} );
</script>
