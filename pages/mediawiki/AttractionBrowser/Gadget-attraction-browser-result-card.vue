<template>
	<!-- One result in the Photos view. Framed, because it sits beside siblings
	     in a grid. The photo box keeps its 4:3 whether or not there is a photo,
	     so a gap is as visible as a photo and the grid keeps its shape. -->
	<article
		class="ab-card"
		:class="{ 'ab-card--defunct': item.isDefunct }"
		:aria-busy="pending ? 'true' : null">

		<div
			class="ab-card__photo"
			:class="{ 'ab-card__photo--over': over }"
			@dragenter="onDragOver"
			@dragover="onDragOver"
			@dragleave="onDragLeave"
			@drop="onDrop">

			<!-- The title link below goes to the same article, so this one is
			     skipped by Tab and screen readers rather than read twice. -->
			<a v-if="thumbUrl" :href="articleUrl" tabindex="-1" aria-hidden="true">
				<img :src="thumbUrl" alt="" loading="lazy">
			</a>

			<!-- Published and waiting for the reload to bring it back. Words,
			     not a spinner: there is no old photo to keep on screen. -->
			<div v-else-if="pending" class="ab-card__empty">
				<span class="ab-card__empty-title">Adding your photo</span>
				<span class="ab-card__empty-note">This can take a few seconds.</span>
			</div>

			<div v-else-if="over" class="ab-card__empty">
				<svg class="ab-card__empty-icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 4v11M7 10l5 5 5-5M5 20h14"></path></svg>
				<span class="ab-card__empty-title">Drop to add a photo of {{ item.name }}</span>
			</div>

			<div v-else class="ab-card__empty">
				<svg class="ab-card__empty-icon" viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="5" width="18" height="14" rx="2"></rect><circle cx="9" cy="10" r="1.5"></circle><path d="M21 16l-5-5-9 8"></path></svg>
				<span class="ab-card__empty-note">No photo yet</span>
				<cdx-button
					v-if="canAdd"
					:aria-label="'Add a photo of ' + item.name"
					@click="pick"
				>Add a photo</cdx-button>
				<a v-else :href="wizardUrl" class="ab-card__empty-link">Upload a photo</a>
			</div>
		</div>

		<div class="ab-card__body">
			<a class="ab-card__title" :href="articleUrl">{{ item.name }}</a>
			<span v-if="subtitleText" class="ab-card__subtitle">{{ subtitleText }}</span>
			<!-- Why this card matched at all, as the row says it. -->
			<span v-if="provenanceFlag || item.formerly" class="ab-card__past">
				<span v-if="provenanceFlag" class="ab-result-row__past-flag">{{ provenanceFlag }}</span>{{ provenanceFlag && item.formerly ? ' · ' : '' }}{{ item.formerly }}
			</span>
			<div class="ab-card__meta">
				<!-- The year first: it is what the list is most often ordered by,
				     and every card has a place for it. Then one stat, the sorted
				     one when the sort is a stat. -->
				<span class="ab-card__facts">
					<template v-if="item.opened">{{ item.opened }}</template>
					<template v-if="item.opened && stat"> · </template>
					<template v-if="stat"><span
						v-if="stat.convertable"
						class="convertable-length"
						:data-unit="stat.storedUnit || 'metric'"
						:data-original="stat.value + ( stat.unit ? ' ' + stat.unit : '' )"
						v-html="stat.value + ( stat.unit ? ' ' + stat.unit : '' )"
					></span><template v-else>{{ stat.value }}{{ stat.unit && !statHideUnit ? ' ' + stat.unit : '' }}</template><template v-if="stat.statLabel">{{ ' ' + stat.statLabel }}</template></template>
				</span>
				<span
					class="t-status"
					:class="'t-status--' + ( item.statusGroup || 'ended' )"
				>{{ item.statusLabel }}</span>
			</div>
		</div>
	</article>
</template>

<script>
const { defineComponent, computed, ref } = require( 'vue' );
const { CdxButton } = require( '@wikimedia/codex' );
const { thumbUrlFor } = require( './attraction-browser-api.js' );

// Where a reader who can't use the in-place dialog goes instead: the same page
// the infobox's empty slot links to.
const WIZARD_PAGE = 'Coasterpedia:Image Wizard';

module.exports = exports = defineComponent( {
	name: 'AbResultCard',
	components: { CdxButton },

	props: {
		item: { type: Object, required: true },
		// The list's stat columns, as the rows get them. The card shows one.
		statColumns: { type: Array, default: () => [] },
		sortKey: { type: String, default: '' },
		// Whether this reader can upload from here: signed in with the upload
		// right, and the wizard loaded. main.vue decides once for the page.
		canUpload: { type: Boolean, default: false },
		// A photo was published from this card and the list is reloading.
		pending: { type: Boolean, default: false },
	},

	emits: [ 'add' ],

	setup( props, { emit } ) {
		const thumbUrl   = computed( () => thumbUrlFor( props.item.image ) );
		const articleUrl = computed( () => mw.util.getUrl( props.item.pageTitle ) );
		const wizardUrl  = mw.util.getUrl( WIZARD_PAGE );

		// Lua builds the subject only for a row with a gap and a table the
		// wizard knows, so a missing one means a plain link.
		const canAdd = computed( () => props.canUpload && !!props.item.upload );

		const subtitleText = computed( () => {
			const s = props.item.subtitle;
			if ( !s ) return '';
			return s.text || s.simple || '';
		} );

		// The same three answers the row gives.
		const provenanceFlag = computed( () => {
			const renamed   = !!props.item.isRenamedMatch;
			const relocated = !!props.item.isFormerlyMatch && !props.item.isDefunct;
			if ( renamed && relocated ) return 'Renamed and relocated';
			if ( renamed ) return 'Renamed';
			if ( relocated ) return 'Relocated';
			return '';
		} );

		// The sorted stat if the sort is one, else the first column this card
		// has a value for.
		const statColumn = computed( () => {
			const stats = props.item.stats || [];
			const has = col => stats.some( s => s.key === col.key );
			return props.statColumns.find( col => col.key === props.sortKey && has( col ) ) ||
				props.statColumns.find( has ) || null;
		} );
		const stat = computed( () => {
			const col = statColumn.value;
			return col ? ( props.item.stats || [] ).find( s => s.key === col.key ) : null;
		} );
		const statHideUnit = computed( () => !!( statColumn.value && statColumn.value.hideUnit ) );

		// ── Adding a photo ──────────────────────────────────────────────────
		// The picker opens inside the click, which is what lets the browser
		// show it at all; the dialog opens once there are files.

		let picker = null;
		function pick() {
			if ( !picker ) {
				picker = document.createElement( 'input' );
				picker.type = 'file';
				picker.accept = 'image/*';
				picker.multiple = true;
				picker.style.display = 'none';
				picker.addEventListener( 'change', function () {
					const files = imagesFrom( picker.files );
					picker.value = '';
					if ( files.length ) emit( 'add', props.item, files );
				} );
				document.body.appendChild( picker );
			}
			picker.click();
		}

		function imagesFrom( list ) {
			return Array.prototype.slice.call( list || [] ).filter(
				f => f && f.type && f.type.indexOf( 'image/' ) === 0 );
		}

		// The whole photo box is the drop target, as the infobox's empty slot
		// is, and only while it is empty and the reader can upload.
		const over = ref( false );
		const droppable = computed( () => canAdd.value && !thumbUrl.value && !props.pending );

		// Without preventDefault on dragover the drop never fires and the
		// browser opens the file instead.
		function onDragOver( ev ) {
			if ( !droppable.value ) return;
			ev.preventDefault();
			over.value = true;
		}
		// Crossing onto a child fires dragleave on the box itself.
		function onDragLeave( ev ) {
			if ( ev.relatedTarget && ev.currentTarget.contains( ev.relatedTarget ) ) return;
			over.value = false;
		}
		function onDrop( ev ) {
			if ( !droppable.value ) return;
			ev.preventDefault();
			over.value = false;
			const files = imagesFrom( ev.dataTransfer && ev.dataTransfer.files );
			if ( files.length ) emit( 'add', props.item, files );
		}

		return {
			thumbUrl, articleUrl, wizardUrl, canAdd, subtitleText, provenanceFlag,
			stat, statHideUnit, pick, over, onDragOver, onDragLeave, onDrop,
		};
	}
} );
</script>
