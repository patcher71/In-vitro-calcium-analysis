# In vitro calcium analysis
Basic tool for analyzing in vitro calcium fluorescence data

This program was developed with the help of Claude AI to analyze calcium fluorescence in rodent brain slices.  It performs basic time-series ROI analysis for individual files, as well as the option to compare several files taken at different time points.  ROIs are analyzed and plotted as deltaF/F0 and data can be exported to Excel or as image files for later use.

## Main tab

The user begins by selecting a root directory and the desired .TIF file (typically a 'stack' consisting of multiple frames collected at set intervals by MicroManager or some other program). 
The user may choose to exclude some of the initial frames and perform simple smoothing to improve image quality.  After setting these options, hit the Load & Process button and the file will load in the main tab. Here I have excluded the first 10 frames (due to the rapid decrease in fluorescence that occurs in the first few seconds when the camera shutter is opened). Frames can be played back or scrolled through if desired.  NOTE: the program will attempt to read the frames per second from the file, but if it can't find the info it will revert to 5 fps on the playback. 

<img width="1287" height="1070" alt="image" src="https://github.com/user-attachments/assets/9af3a299-a2c5-4a35-955b-e7743dc2d145" />
