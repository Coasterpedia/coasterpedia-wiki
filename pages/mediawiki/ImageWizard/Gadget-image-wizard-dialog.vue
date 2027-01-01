<template>
	<cdx-dialog
		class="iw-dialog"
		:open="isOpen"
		:title="title"
		close-button-label="Close"
		:use-close-button="true"
		@update:open="onToggle"
	>
		<!-- Between "published" and "gone": the photos are live, but the article
		     behind this dialog still holds the render it had before they existed,
		     and Cargo needs a moment before a purge would even help. Saying so
		     beats a frozen dialog or a reload that lands on the same empty slot. -->
		<div v-if="refreshing" class="iw-progress">
			<span class="iw-progress__text">Updating the page…</span>
			<cdx-progress-bar :aria-label="'Updating the page'" inline></cdx-progress-bar>
		</div>

		<main-wizard
			v-else-if="isOpen"
			:key="runKey"
			mode="inplace"
			:initial-files="files"
			:initial-urls="urls"
			:link-entry="linkEntry"
			:preset-subject="subject"
			:locations="locations"
			:subject-label="label"
			@dirty="onDirty"
			@published="onPublished"
			@close="close( true )"
		></main-wizard>
	</cdx-dialog>
</template>

<script>
// The in-place journey's container. It knows nothing about the journey itself —
// it owns the dialog, the discard guard, and the one thing that has to happen
// after a successful upload: the article the photo now belongs to is still
// showing its parser-cached "no photo" render, so closing purges it and
// reloads. That is what makes Finish's "close this to view your changes" true
// rather than a promise the page then fails to keep.
//
// Mounted at page level by image-wizard.js and driven imperatively — vm.open(),
// mirroring image-lightbox-overlay.vue.
//
// A caller drawing its own DOM (the Attractions Browser's photo cards) passes
// onDone instead of relying on the reload: the purge still happens, then the
// dialog closes and onDone redraws what it needs to. A reload there would
// throw away the reader's filters.
const { defineComponent, ref } = require( 'vue' );
const { CdxDialog, CdxProgressBar } = require( '@wikimedia/codex' );
const MainWizard = require( './image-wizard-main.vue' );
const api = require( './image-wizard-api.js' );

// Longest we will hold someone in "Updating the page…" waiting on Cargo before
// reloading anyway. The poll behind refreshAfterPublish can run to ~9s in the
// worst case; this is the point where waiting stops being worth it.
const REFRESH_TIMEOUT_MS = 12000;

module.exports = exports = defineComponent( {
	name: 'ImageWizardDialog',
	components: { CdxDialog, CdxProgressBar, MainWizard },

	setup() {
		const isOpen     = ref( false );
		const files      = ref( [] );
		// Handed-over source links (?iw-url=) — the other way in, instead of files.
		const urls       = ref( [] );
		// Opened from "From link": no files yet, the wizard asks for a link.
		const linkEntry  = ref( false );
		const subject    = ref( null );
		const locations  = ref( null );
		const label      = ref( '' );
		const page       = ref( '' );
		// Work in progress that closing would throw away.
		const dirty      = ref( false );
		// publishBatch's live result rows, or null until something publishes.
		const published  = ref( null );
		const refreshing = ref( false );
		// Bumped on every open so a second run mounts a fresh wizard rather than
		// resuming the last one's queue.
		const runKey     = ref( 0 );
		const title      = ref( 'Add a photo' );
		// The caller's own refresh, in place of the reload. Not reactive: it is a
		// function, and nothing renders from it.
		let onDone = null;

		function open( payload ) {
			onDone = ( payload && typeof payload.onDone === 'function' ) ? payload.onDone : null;
			files.value      = ( payload && payload.files ) || [];
			urls.value       = ( payload && payload.urls ) || [];
			linkEntry.value  = !!( payload && payload.linkEntry );
			subject.value    = ( payload && payload.subject ) || null;
			locations.value  = ( payload && payload.locations ) || null;
			label.value      = ( payload && payload.label ) || '';
			page.value       = ( payload && payload.page ) || mw.config.get( 'wgPageName' );
			title.value      = label.value ? 'Add a photo of ' + label.value : 'Add a photo';
			dirty.value      = false;
			published.value  = null;
			refreshing.value = false;
			runKey.value    += 1;
			isOpen.value     = true;
		}

		function onDirty( value ) { dirty.value = value; }
		function onPublished( rows ) { published.value = rows || []; }

		// `deliberate` marks the wizard's own exit (Finish's button), which is
		// never a discard and so never needs confirming.
		function close( deliberate ) {
			// Already on the way out — a second Close (or Escape) must not start
			// another refresh race.
			if ( refreshing.value ) { return; }
			if ( !deliberate && dirty.value && !published.value ) {
				// Same judgement as main's beforeunload guard: photos picked but
				// not published exist only in this tab, so leaving really does
				// destroy them.
				if ( !window.confirm( 'Discard these photos? They haven’t been published yet.' ) ) {
					return;
				}
			}
			if ( !published.value ) {
				isOpen.value = false;
				return;
			}
			// Nothing published is nothing to see; something published means the
			// article behind this dialog is stale. refreshAfterPublish waits for
			// Cargo to actually hold the new rows before purging (purging early
			// would only re-cache the empty render), then purges every page the
			// subject touches — which includes the one we are standing on. The
			// dialog stays up, showing why, until it is safe to reload.
			refreshing.value = true;
			Promise.race( [
				api.refreshAfterPublish( published.value ),
				// A hard stop: Cargo replication lagging is not a reason to trap
				// someone in a dialog. Worst case the reload is a beat early and
				// the reader sees the slot fill on their next visit.
				new Promise( function ( resolve ) { setTimeout( resolve, REFRESH_TIMEOUT_MS ); } )
			] ).then( function () {
				// refreshAfterPublish purges what the photos' SUBJECT points at.
				// This purges what we are about to reload onto, which is the same
				// page in the ordinary case and cheap insurance when it isn't.
				return api.purgeTitles( [ page.value ] );
			} ).then( function () {
				if ( !onDone ) {
					window.location.reload();
					return;
				}
				const done = onDone;
				onDone = null;
				refreshing.value = false;
				isOpen.value = false;
				done( published.value );
			} );
		}

		function onToggle( value ) {
			if ( !value ) { close( false ); }
		}

		return { isOpen, files, urls, linkEntry, subject, locations, label, dirty, published, refreshing, runKey, title,
			open, close, onToggle, onDirty, onPublished };
	}
} );
</script>
