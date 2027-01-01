<template>
	<section class="iw-originals">
		<div class="iw-stage__head">
			<h2 class="iw-stage__title">Add the full-size photos</h2>
			<p class="iw-stage__sub">
				Flickr only sends us small copies. Open {{ photos.length === 1 ? 'the photo' : 'each photo' }} on Flickr and download the original, or the biggest size there is,
				then drop {{ photos.length === 1 ? 'the file' : 'the files' }} here.
				{{ photos.length === 1 ? '' : 'You can drop them all at once. We match them by file name, so don’t rename them.' }}
				You can also continue with the small {{ photos.length === 1 ? 'copy' : 'copies' }}.
			</p>
		</div>

		<label
			class="iw-dropzone iw-dropzone--compact"
			:class="{ 'iw-dropzone--over': dragOver }"
			@dragover.prevent="dragOver = true"
			@dragleave.prevent="dragOver = false"
			@drop.prevent="onDrop"
		>
			<cdx-icon :icon="cdxIconUpload" class="iw-dropzone__icon"></cdx-icon>
			<span class="iw-dropzone__text">Drop downloaded photos here, or click to choose</span>
			<input type="file" accept="image/*" multiple class="iw-dropzone__input" @change="onPick">
		</label>

		<cdx-message v-if="strays.length" type="warning" inline>
			<p>We couldn’t match these:</p>
			<ul class="iw-dupe-list">
				<li v-for="( s, i ) in strays" :key="i">{{ s.name }}: {{ s.message }}</li>
			</ul>
		</cdx-message>

		<ul class="iw-queue__list">
			<li v-for="p in photos" :key="p.id" class="iw-queue__item iw-originals__item">
				<img v-if="p.thumb" :src="p.thumb" class="iw-queue__thumb" alt="">
				<div class="iw-originals__what">
					<span class="iw-originals__name">{{ p.name }}</span>
					<span class="iw-originals__note" :class="{ 'iw-originals__note--error': noteFor( p ).error }">{{ noteFor( p ).text }}</span>
				</div>
				<template v-if="!p.small.added">
					<a :href="p.small.page" target="_blank" rel="noopener">Open on Flickr</a>
					<cdx-button :disabled="working[ p.id ]" :aria-label="'Add the full-size file for ' + p.name" @click="chooseFor( p )">Add file</cdx-button>
				</template>
			</li>
		</ul>
		<input ref="oneInput" type="file" accept="image/*" class="iw-dropzone__input" @change="onPickOne">
	</section>
</template>

<script>
// The photos Flickr sent us a small copy of, and somewhere to put the originals.
// Shown on the Source stage. What has been added lives on the record (`small`),
// so it survives Back; only what is happening right now is kept here.
const { defineComponent, ref, reactive } = require( 'vue' );
const { CdxButton, CdxIcon, CdxMessage } = require( '@wikimedia/codex' );
const { cdxIconUpload } = require( './icons.json' );
const api = require( './image-wizard-api.js' );
const flickr = require( './image-wizard-flickr.js' );

module.exports = exports = defineComponent( {
	name: 'ImageWizardOriginals',
	components: { CdxButton, CdxIcon, CdxMessage },

	props: { photos: { type: Array, required: true } },
	// `busy` holds Continue: a stage that has gone can't patch the record.
	emits: [ 'patch', 'busy' ],

	setup( props, { emit } ) {
		const dragOver = ref( false );
		const strays   = ref( [] );
		const oneInput = ref( null );
		const working  = reactive( {} );
		const errors   = reactive( {} );
		let choosing = null;

		async function add( pairs ) {
			const todo = pairs.filter( ( p ) => !working[ p.photo.id ] );
			if ( !todo.length ) { return; }
			todo.forEach( function ( p ) { working[ p.photo.id ] = true; delete errors[ p.photo.id ]; } );
			emit( 'busy', true );
			await api.runPool( todo, api.CONCURRENCY, async function ( p ) {
				try {
					emit( 'patch', [ await flickr.takeOriginal( p.file, p.photo ) ] );
				} catch ( e ) {
					errors[ p.photo.id ] = String( ( e && e.message ) || e );
				}
				delete working[ p.photo.id ];
			} );
			if ( !Object.keys( working ).length ) { emit( 'busy', false ); }
		}

		function addFiles( list ) {
			const files = Array.prototype.slice.call( list || [] );
			if ( !files.length ) { return Promise.resolve(); }
			const waiting = props.photos.filter( flickr.isSmall );
			const m = flickr.matchDownloads( files, waiting, ( p ) => p.small.page );
			strays.value = m.strays;
			return add( m.pairs );
		}
		function onDrop( e ) { dragOver.value = false; return addFiles( e.dataTransfer && e.dataTransfer.files ); }
		function onPick( e ) { const p = addFiles( e.target.files ); e.target.value = ''; return p; }

		// One file for one row, for a download that has been renamed.
		function chooseFor( photo ) { choosing = photo; oneInput.value.click(); }
		function onPickOne( e ) {
			const file = e.target.files[ 0 ], photo = choosing;
			e.target.value = '';
			choosing = null;
			return file && photo ? add( [ { file: file, photo: photo } ] ) : Promise.resolve();
		}

		function noteFor( p ) {
			const s = p.small;
			if ( working[ p.id ] ) { return { text: 'Adding…' }; }
			if ( s.added ) {
				// Some photographers don't offer the original, so the best there is will do.
				const less = flickr.stillSmall( s, s );
				return { text: ( less ? 'Added at ' : 'Full size added, ' ) + s.width + ' × ' + s.height + '.' +
					( less ? ' The original is ' + s.fullWidth + ' × ' + s.fullHeight + '.' : '' ) +
					( s.turned ? ' It’s on its side, so turn it with Rotate 90° on its file page after you upload it.' : '' ) };
			}
			if ( errors[ p.id ] ) { return { text: errors[ p.id ], error: true }; }
			return { text: 'We have ' + s.width + ' × ' + s.height + '. The original is ' + s.fullWidth + ' × ' + s.fullHeight + '.' };
		}

		return { dragOver, strays, oneInput, working, onDrop, onPick, chooseFor, onPickOne, noteFor, addFiles, add, cdxIconUpload };
	}
} );
</script>
