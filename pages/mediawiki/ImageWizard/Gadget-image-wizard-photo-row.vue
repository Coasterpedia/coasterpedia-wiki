<template>
	<div class="iw-photorow">
		<div class="iw-photorow__media">
			<img v-if="photo.thumb" :src="photo.thumb" class="iw-photorow__img" alt="">
			<div v-else class="iw-photorow__noimg"></div>
			<slot name="media"></slot>
		</div>
		<div class="iw-photorow__body">
			<p v-if="heading" class="iw-photorow__heading">{{ heading }}</p>
			<slot></slot>
		</div>
	</div>
</template>

<script>
// Shared split-view row: a larger thumbnail on the left, a controls area on the
// right (default slot). One row per photo, stacked into a long list — used by
// the Details stage (title / description / date / coords per photo) and the
// Source stage's per-photo licence mode (the licence picker per photo). Purely
// presentational; the parent owns state and data flow. The `media` slot sits
// under the thumbnail, for an action on the photo itself.
const { defineComponent } = require( 'vue' );

module.exports = exports = defineComponent( {
	name: 'ImageWizardPhotoRow',
	props: {
		photo:   { type: Object, required: true },
		heading: { type: String, default: '' }
	}
} );
</script>
